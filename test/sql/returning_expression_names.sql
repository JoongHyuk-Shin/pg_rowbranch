\set VERBOSITY sqlstate
SET client_min_messages = warning;
\pset format unaligned
\pset footer off
CREATE EXTENSION pg_rowbranch;
CREATE TABLE other (n int PRIMARY KEY, label text);
INSERT INTO other VALUES (1, 'one'), (2, 'two'), (3, 'three');
CREATE TABLE twin (id int PRIMARY KEY, val text, qty int);
INSERT INTO twin SELECT k, 'v' || k, k FROM generate_series(1, 20) k;
CREATE TABLE shop (id int PRIMARY KEY, val text, qty int);
INSERT INTO shop SELECT k, 'v' || k, k FROM generate_series(1, 20) k;
SELECT rowbranch.enable('shop') \g /dev/null
SELECT rowbranch.create_branch('f') \g /dev/null
UPDATE twin SET qty = qty + 1 WHERE id = 1 RETURNING val, (SELECT count(*) FROM other);
UPDATE shop SET qty = qty + 1 WHERE id = 1 RETURNING val, (SELECT count(*) FROM other);
UPDATE twin SET qty = qty + 1 WHERE id = 2 RETURNING (SELECT max(n) FROM other), (SELECT o.label FROM other o WHERE o.n = twin.id), val;
UPDATE shop SET qty = qty + 1 WHERE id = 2 RETURNING (SELECT max(n) FROM other), (SELECT o.label FROM other o WHERE o.n = shop.id), val;
UPDATE twin SET qty = qty + 1 WHERE id = 3 RETURNING upper(val), val::varchar, COALESCE(val, 'x'), CASE WHEN qty > 0 THEN 'some' END, EXISTS (SELECT 1 FROM other), ARRAY(SELECT n FROM other ORDER BY n), qty + 1, NULLIF(qty, 0), GREATEST(qty, id), ROW(id, val);
UPDATE shop SET qty = qty + 1 WHERE id = 3 RETURNING upper(val), val::varchar, COALESCE(val, 'x'), CASE WHEN qty > 0 THEN 'some' END, EXISTS (SELECT 1 FROM other), ARRAY(SELECT n FROM other ORDER BY n), qty + 1, NULLIF(qty, 0), GREATEST(qty, id), ROW(id, val);
UPDATE twin SET qty = qty + 1 WHERE id IN (4, 5) RETURNING id, (SELECT count(*) FROM other), (SELECT min(label) FROM other) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
UPDATE shop SET qty = qty + 1 WHERE id IN (4, 5) RETURNING id, (SELECT count(*) FROM other), (SELECT min(label) FROM other) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
UPDATE twin SET qty = o.n FROM other o WHERE twin.id = o.n + 5 AND o.n = 1 RETURNING twin.id, (SELECT count(*) FROM other), o.label;
UPDATE shop SET qty = o.n FROM other o WHERE shop.id = o.n + 5 AND o.n = 1 RETURNING shop.id, (SELECT count(*) FROM other), o.label;
DELETE FROM twin WHERE id = 7 RETURNING val, (SELECT count(*) FROM other);
DELETE FROM shop WHERE id = 7 RETURNING val, (SELECT count(*) FROM other);
DELETE FROM twin WHERE id IN (8, 9) RETURNING id, (SELECT max(n) FROM other), lower(val) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
DELETE FROM shop WHERE id IN (8, 9) RETURNING id, (SELECT max(n) FROM other), lower(val) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
INSERT INTO twin VALUES (30, 'new', 1) RETURNING val, (SELECT count(*) FROM other);
INSERT INTO shop VALUES (30, 'new', 1) RETURNING val, (SELECT count(*) FROM other);
INSERT INTO twin VALUES (10, 'up', 1) ON CONFLICT (id) DO UPDATE SET qty = twin.qty + 1 RETURNING val, (SELECT count(*) FROM other), (SELECT min(n) FROM other);
INSERT INTO shop VALUES (10, 'up', 1) ON CONFLICT (id) DO UPDATE SET qty = shop.qty + 1 RETURNING val, (SELECT count(*) FROM other), (SELECT min(n) FROM other);
INSERT INTO twin VALUES (11, 'up', 1) ON CONFLICT DO NOTHING RETURNING val, (SELECT count(*) FROM other);
INSERT INTO shop VALUES (11, 'up', 1) ON CONFLICT DO NOTHING RETURNING val, (SELECT count(*) FROM other);
MERGE INTO twin USING (VALUES (12)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 RETURNING twin.val, (SELECT count(*) FROM other);
MERGE INTO shop USING (VALUES (12)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 RETURNING shop.val, (SELECT count(*) FROM other);
WITH moved AS (UPDATE twin SET qty = qty + 1 WHERE id = 13 RETURNING val, (SELECT count(*) FROM other)) SELECT * FROM moved;
WITH moved AS (UPDATE shop SET qty = qty + 1 WHERE id = 13 RETURNING val, (SELECT count(*) FROM other)) SELECT * FROM moved;
UPDATE twin SET qty = qty + 1 WHERE id = 14 RETURNING old.qty, new.qty, (SELECT count(*) FROM other), (SELECT sum(n) FROM other) AS total;
UPDATE shop SET qty = qty + 1 WHERE id = 14 RETURNING old.qty, new.qty, (SELECT count(*) FROM other), (SELECT sum(n) FROM other) AS total;
SET rowbranch.branch = 'f';
UPDATE twin SET qty = qty + 1 WHERE id = 15 RETURNING val, (SELECT count(*) FROM other);
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING val, (SELECT count(*) FROM other);
UPDATE twin SET qty = qty + 1 WHERE id = 15 RETURNING val, (SELECT max(label) FROM other), upper(val);
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING val, (SELECT max(label) FROM other), upper(val);
UPDATE twin SET qty = qty + 1 WHERE id IN (15, 16) RETURNING id, (SELECT count(*) FROM other) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
UPDATE shop SET qty = qty + 1 WHERE id IN (15, 16) RETURNING id, (SELECT count(*) FROM other) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
DELETE FROM twin WHERE id = 17 RETURNING val, (SELECT count(*) FROM other);
DELETE FROM shop WHERE id = 17 RETURNING val, (SELECT count(*) FROM other);
INSERT INTO twin VALUES (31, 'new', 1) RETURNING val, (SELECT count(*) FROM other);
INSERT INTO shop VALUES (31, 'new', 1) RETURNING val, (SELECT count(*) FROM other);
INSERT INTO twin VALUES (18, 'up', 1) ON CONFLICT (id) DO UPDATE SET qty = twin.qty + 1 RETURNING val, (SELECT count(*) FROM other);
INSERT INTO shop VALUES (18, 'up', 1) ON CONFLICT (id) DO UPDATE SET qty = shop.qty + 1 RETURNING val, (SELECT count(*) FROM other);
MERGE INTO twin USING (VALUES (19)) v(id) ON twin.id = v.id WHEN MATCHED THEN DELETE RETURNING twin.val, (SELECT count(*) FROM other);
MERGE INTO shop USING (VALUES (19)) v(id) ON shop.id = v.id WHEN MATCHED THEN DELETE RETURNING shop.val, (SELECT count(*) FROM other);
RESET rowbranch.branch;
DROP TABLE shop, twin, other;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
