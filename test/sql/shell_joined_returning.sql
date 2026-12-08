\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, grp int) \;
INSERT INTO items SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;
CREATE TABLE items_f (id int PRIMARY KEY, val text NOT NULL, n int, grp int) \;
INSERT INTO items_f SELECT k, 'v' || k, k, 1 FROM generate_series(1, 60) k;
CREATE TABLE items_m (id int PRIMARY KEY, val text NOT NULL, n int, grp int) \;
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
CREATE ROLE rb_cols;
GRANT SELECT (val, grp), UPDATE (val) ON items, items_f, items_m TO rb_cols;
GRANT SELECT ON groups TO rb_cols;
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
UPDATE items_f t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.id IN (2, 12) RETURNING t.id, t.val, g.label, label, g \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.id IN (2, 12) RETURNING t.id, t.val, g.label, label, g \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.id IN (2, 12) RETURNING t.id, t.val, g.label, label, g \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.id IN (2, 12) RETURNING t.id, t.val, g.label, label, g \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET n = n + 1 FROM groups g WHERE t.grp = g.grp AND t.id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET n = n + 1 FROM groups g WHERE t.grp = g.grp AND t.id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET n = n + 1 FROM groups g WHERE t.grp = g.grp AND t.id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET n = n + 1 FROM groups g WHERE t.grp = g.grp AND t.id IN (3, 13) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_f t USING groups g WHERE t.grp = g.grp AND t.id IN (4, 14) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id IN (4, 14) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_m t USING groups g WHERE t.grp = g.grp AND t.id IN (4, 14) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id IN (4, 14) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET grp = 2 FROM groups g WHERE t.grp = g.grp AND t.id IN (5, 15) RETURNING g.label, g.*, t.grp, length(g.label) + t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET grp = 2 FROM groups g WHERE t.grp = g.grp AND t.id IN (5, 15) RETURNING g.label, g.*, t.grp, length(g.label) + t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET grp = 2 FROM groups g WHERE t.grp = g.grp AND t.id IN (5, 15) RETURNING g.label, g.*, t.grp, length(g.label) + t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET grp = 2 FROM groups g WHERE t.grp = g.grp AND t.id IN (5, 15) RETURNING g.label, g.*, t.grp, length(g.label) + t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (val, n) = (SELECT g.label, g.grp * 100 FROM groups g WHERE g.grp = items_f.grp) WHERE id IN (6, 16) RETURNING val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (SELECT g.label, g.grp * 100 FROM groups g WHERE g.grp = items.grp) WHERE id IN (6, 16) RETURNING val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (val, n) = (SELECT g.label, g.grp * 100 FROM groups g WHERE g.grp = items_m.grp) WHERE id IN (6, 16) RETURNING val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (SELECT g.label, g.grp * 100 FROM groups g WHERE g.grp = items.grp) WHERE id IN (6, 16) RETURNING val, n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET (val, n) = (SELECT p.tag || '!', length(p.tag)), grp = 3 FROM pairs p WHERE t.id = p.id AND p.tag = 'b' AND t.id IN (7, 17) RETURNING t.val, t.n, t.grp, p.tag \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET (val, n) = (SELECT p.tag || '!', length(p.tag)), grp = 3 FROM pairs p WHERE t.id = p.id AND p.tag = 'b' AND t.id IN (7, 17) RETURNING t.val, t.n, t.grp, p.tag \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET (val, n) = (SELECT p.tag || '!', length(p.tag)), grp = 3 FROM pairs p WHERE t.id = p.id AND p.tag = 'b' AND t.id IN (7, 17) RETURNING t.val, t.n, t.grp, p.tag \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET (val, n) = (SELECT p.tag || '!', length(p.tag)), grp = 3 FROM pairs p WHERE t.id = p.id AND p.tag = 'b' AND t.id IN (7, 17) RETURNING t.val, t.n, t.grp, p.tag \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (n, grp) = (SELECT id, id FROM picks WHERE id < 0) WHERE id IN (8, 18) RETURNING val, n, grp \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (n, grp) = (SELECT id, id FROM picks WHERE id < 0) WHERE id IN (8, 18) RETURNING val, n, grp \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (n, grp) = (SELECT id, id FROM picks WHERE id < 0) WHERE id IN (8, 18) RETURNING val, n, grp \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (n, grp) = (SELECT id, id FROM picks WHERE id < 0) WHERE id IN (8, 18) RETURNING val, n, grp \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (n, grp) = (SELECT id, id FROM picks WHERE id < 3) WHERE id IN (9, 19) RETURNING val;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (n, grp) = (SELECT id, id FROM picks WHERE id < 3) WHERE id IN (9, 19) RETURNING val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (n, grp) = (SELECT id, id FROM picks WHERE id < 3) WHERE id IN (9, 19) RETURNING val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (n, grp) = (SELECT id, id FROM picks WHERE id < 3) WHERE id IN (9, 19) RETURNING val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (10) RETURNING k) UPDATE items_f SET val = val || '+w' WHERE id IN (10, 20) RETURNING val, (SELECT count(*) FROM noted) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (10) RETURNING k) UPDATE items SET val = val || '+w' WHERE id IN (10, 20) RETURNING val, (SELECT count(*) FROM noted) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (10) RETURNING k) UPDATE items_m SET val = val || '+w' WHERE id IN (10, 20) RETURNING val, (SELECT count(*) FROM noted) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (10) RETURNING k) UPDATE items SET val = val || '+w' WHERE id IN (10, 20) RETURNING val, (SELECT count(*) FROM noted) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_f t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v22', 'own48') RETURNING t.val, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v22', 'own48') RETURNING t.val, g.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_m t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v22', 'own48') RETURNING t.val, g.label;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items t SET val = t.val || '+r' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v22', 'own48') RETURNING t.val, g.label;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_f t SET val = t.val || '+s' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v23', 'own49') RETURNING *;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items t SET val = t.val || '+s' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v23', 'own49') RETURNING *;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items_m t SET val = t.val || '+s' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v23', 'own49') RETURNING *;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET ROLE rb_cols \; UPDATE items t SET val = t.val || '+s' FROM groups g WHERE t.grp = g.grp AND t.val IN ('v23', 'own49') RETURNING *;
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
WITH noted AS (INSERT INTO seen_keys VALUES (24)) UPDATE items_f SET val = val || '+t' WHERE id IN (24, 46);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
WITH noted AS (INSERT INTO seen_keys VALUES (24)) UPDATE items SET val = val || '+t' WHERE id IN (24, 46);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH noted AS (INSERT INTO seen_keys VALUES (24)) UPDATE items_m SET val = val || '+t' WHERE id IN (24, 46);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH noted AS (INSERT INTO seen_keys VALUES (24)) UPDATE items SET val = val || '+t' WHERE id IN (24, 46);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH noted AS (INSERT INTO seen_keys VALUES (25)) DELETE FROM items_f WHERE id IN (25, 47, 99);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
WITH noted AS (INSERT INTO seen_keys VALUES (25)) DELETE FROM items WHERE id IN (25, 47, 99);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH noted AS (INSERT INTO seen_keys VALUES (25)) DELETE FROM items_m WHERE id IN (25, 47, 99);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH noted AS (INSERT INTO seen_keys VALUES (25)) DELETE FROM items WHERE id IN (25, 47, 99);
\set QUIET on
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH m AS (INSERT INTO marks VALUES (26, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1 RETURNING id) UPDATE items_f SET val = val || '+m' WHERE id IN (26, 56) RETURNING val, (SELECT count(*) FROM m) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH m AS (INSERT INTO marks VALUES (26, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1 RETURNING id) UPDATE items SET val = val || '+m' WHERE id IN (26, 56) RETURNING val, (SELECT count(*) FROM m) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH m AS (INSERT INTO marks VALUES (26, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1 RETURNING id) UPDATE items_m SET val = val || '+m' WHERE id IN (26, 56) RETURNING val, (SELECT count(*) FROM m) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH m AS (INSERT INTO marks VALUES (26, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1 RETURNING id) UPDATE items SET val = val || '+m' WHERE id IN (26, 56) RETURNING val, (SELECT count(*) FROM m) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH m AS (INSERT INTO marks VALUES (27, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1) UPDATE items_f SET val = val || '+m' WHERE id IN (27, 57);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
WITH m AS (INSERT INTO marks VALUES (27, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1) UPDATE items SET val = val || '+m' WHERE id IN (27, 57);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH m AS (INSERT INTO marks VALUES (27, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1) UPDATE items_m SET val = val || '+m' WHERE id IN (27, 57);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
WITH m AS (INSERT INTO marks VALUES (27, 1) ON CONFLICT (id) DO UPDATE SET hits = marks.hits + 1) UPDATE items SET val = val || '+m' WHERE id IN (27, 57);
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
UPDATE items_f t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 31 RETURNING t.val, t.grp, g.label;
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
UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 31 RETURNING t.val, t.grp, g.label;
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
UPDATE items_f t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 41 RETURNING t.val, t.grp, g.label;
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
UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 41 RETURNING t.val, t.grp, g.label;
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
UPDATE items_m t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 51 RETURNING t.val, t.grp, g.label;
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
UPDATE items t SET grp = 3 FROM groups g WHERE t.grp = g.grp AND t.id = 51 RETURNING t.val, t.grp, g.label;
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
DELETE FROM items_f t USING groups g WHERE t.grp = g.grp AND t.id = 32 RETURNING *;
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
DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 32 RETURNING *;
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
DELETE FROM items_f t USING groups g WHERE t.grp = g.grp AND t.id = 42 RETURNING *;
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
DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 42 RETURNING *;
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
DELETE FROM items_m t USING groups g WHERE t.grp = g.grp AND t.id = 52 RETURNING *;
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
DELETE FROM items t USING groups g WHERE t.grp = g.grp AND t.id = 52 RETURNING *;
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
UPDATE items_f SET grp = 2 WHERE id = 33;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 33 RETURNING t.val, g.label;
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
UPDATE items SET grp = 2 WHERE id = 33;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 33 RETURNING t.val, g.label;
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
UPDATE items_f SET grp = 2 WHERE id = 43;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 43 RETURNING t.val, g.label;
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
UPDATE items SET grp = 2 WHERE id = 43;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 43 RETURNING t.val, g.label;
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
UPDATE items_m SET grp = 2 WHERE id = 53;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 53 RETURNING t.val, g.label;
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
UPDATE items SET grp = 2 WHERE id = 53;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET val = t.val || '+B' FROM groups g WHERE t.grp = g.grp AND t.id = 53 RETURNING t.val, g.label;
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
UPDATE items_f SET val = val || '+A', n = n + 1000 WHERE id = 34;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 34 RETURNING t.val, t.n, p.tag;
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
UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 34;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 34 RETURNING t.val, t.n, p.tag;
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
UPDATE items_f SET val = val || '+A', n = n + 1000 WHERE id = 44;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 44 RETURNING t.val, t.n, p.tag;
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
UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 44;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 44 RETURNING t.val, t.n, p.tag;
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
UPDATE items_m SET val = val || '+A', n = n + 1000 WHERE id = 54;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 54 RETURNING t.val, t.n, p.tag;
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
UPDATE items SET val = val || '+A', n = n + 1000 WHERE id = 54;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items t SET (val, n) = (SELECT t.val || p.tag, t.n + 1) FROM pairs p WHERE t.id = p.id AND p.tag = 'a' AND t.id = 54 RETURNING t.val, t.n, p.tag;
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
UPDATE items_f SET val = val || '+A' WHERE id = 35;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (35) RETURNING k) UPDATE items_f t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 35 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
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
UPDATE items SET val = val || '+A' WHERE id = 35;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (35) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 35 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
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
UPDATE items_f SET val = val || '+A' WHERE id = 45;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (45) RETURNING k) UPDATE items_f t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 45 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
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
UPDATE items SET val = val || '+A' WHERE id = 45;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (45) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 45 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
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
UPDATE items_m SET val = val || '+A' WHERE id = 55;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (55) RETURNING k) UPDATE items_m t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 55 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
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
UPDATE items SET val = val || '+A' WHERE id = 55;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH noted AS (INSERT INTO seen_keys VALUES (55) RETURNING k) UPDATE items t SET val = t.val || '+B' FROM picks p WHERE t.id = p.id AND t.id = 55 RETURNING t.val, p.id, (SELECT max(k) FROM noted);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items WHERE id = 55;
\o
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING g.label, label$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING *$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$DELETE FROM items t USING groups g WHERE t.grp = g.grp RETURNING g.*$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$WITH noted AS (INSERT INTO seen_keys VALUES (1)) UPDATE items SET val = 'a' WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET (val, n) = (SELECT 'a', 1) WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$WITH d AS (DELETE FROM items WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$WITH d AS (UPDATE items_before SET val = 'x' WHERE id = 99 RETURNING id) UPDATE items SET val = 'a' WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$WITH m AS (INSERT INTO marks VALUES (1, 1) ON CONFLICT (id) DO UPDATE SET hits = 2) UPDATE items SET val = 'a' WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items t SET val = 'a' FROM groups g WHERE t.grp = g.grp RETURNING (SELECT g.label)$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items t SET val = 'a' FROM items rowbranch_before WHERE t.id = rowbranch_before.id AND t.id = 1$rb$) AS shape;
\c
SET client_min_messages = warning;
DROP VIEW items_before;
DROP TABLE items_f, items_m, picks, pairs, groups, seen_keys, items, marks;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY rb_cols;
DROP ROLE rb_cols;
