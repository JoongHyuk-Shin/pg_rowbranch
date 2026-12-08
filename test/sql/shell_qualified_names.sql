\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA other;
CREATE SCHEMA shelf;
CREATE SCHEMA "Odd Schema";
ALTER DATABASE :"testdb" SET search_path = public, shelf;
CREATE TABLE picks (id int PRIMARY KEY);
INSERT INTO picks SELECT generate_series(1, 60);
CREATE TABLE other.items (id int PRIMARY KEY);
INSERT INTO other.items SELECT generate_series(1, 60);
\o
\c
\o /dev/null
CREATE TABLE public.items (id int PRIMARY KEY, val text, n int);
INSERT INTO public.items SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE public.items_m (id int PRIMARY KEY, val text, n int);
INSERT INTO public.items_m SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE public.items_f (id int PRIMARY KEY, val text, n int);
INSERT INTO public.items_f SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE other.goods (id int PRIMARY KEY, val text, n int);
INSERT INTO other.goods SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE other.goods_m (id int PRIMARY KEY, val text, n int);
INSERT INTO other.goods_m SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE other.goods_f (id int PRIMARY KEY, val text, n int);
INSERT INTO other.goods_f SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE shelf.boxes (id int PRIMARY KEY, val text, n int);
INSERT INTO shelf.boxes SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE shelf.boxes_m (id int PRIMARY KEY, val text, n int);
INSERT INTO shelf.boxes_m SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE shelf.boxes_f (id int PRIMARY KEY, val text, n int);
INSERT INTO shelf.boxes_f SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE "Odd Schema"."Odd Items" (id int PRIMARY KEY, val text, n int);
INSERT INTO "Odd Schema"."Odd Items" SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE "Odd Schema"."Odd Items_m" (id int PRIMARY KEY, val text, n int);
INSERT INTO "Odd Schema"."Odd Items_m" SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE TABLE "Odd Schema"."Odd Items_f" (id int PRIMARY KEY, val text, n int);
INSERT INTO "Odd Schema"."Odd Items_f" SELECT k, 'v' || k, k FROM generate_series(1, 60) k;
\o
\c
\o /dev/null
CREATE VIEW iv AS SELECT * FROM items;
CREATE VIEW iv_m AS SELECT * FROM items_m;
CREATE VIEW iv_f AS SELECT * FROM items_f;
\o
\c
\o /dev/null
SELECT rowbranch.enable('public.items');
SELECT rowbranch.enable('other.goods');
SELECT rowbranch.enable('shelf.boxes');
SELECT rowbranch.enable('"Odd Schema"."Odd Items"');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET val = public.items_f.val || 'a', n = public.items_f.n * 10 WHERE public.items_f.id IN (1, 2) OR public.items_f.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'a', n = public.items.n * 10 WHERE public.items.id IN (1, 2) OR public.items.n = 41;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET val = public.items_m.val || 'a', n = public.items_m.n * 10 WHERE public.items_m.id IN (1, 2) OR public.items_m.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'a', n = public.items.n * 10 WHERE public.items.id IN (1, 2) OR public.items.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET val = :"testdb".public.items_f.val || 'b' WHERE :"testdb".public.items_f.id IN (3, 42);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET val = :"testdb".public.items.val || 'b' WHERE :"testdb".public.items.id IN (3, 42);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET val = :"testdb".public.items_m.val || 'b' WHERE :"testdb".public.items_m.id IN (3, 42);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET val = :"testdb".public.items.val || 'b' WHERE :"testdb".public.items.id IN (3, 42);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET val = public.items_f.val || 'c' WHERE public.items_f.id = 4;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'c' WHERE public.items.id = 4;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET val = public.items_m.val || 'c' WHERE public.items_m.id = 4;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'c' WHERE public.items.id = 4;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = public.items_f.n + 1 WHERE public.items_f.id = 5 RETURNING public.items_f.id, public.items_f.n, :"testdb".public.items_f.val, public.items_f.*;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = public.items.n + 1 WHERE public.items.id = 5 RETURNING public.items.id, public.items.n, :"testdb".public.items.val, public.items.*;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = public.items_m.n + 1 WHERE public.items_m.id = 5 RETURNING public.items_m.id, public.items_m.n, :"testdb".public.items_m.val, public.items_m.*;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = public.items.n + 1 WHERE public.items.id = 5 RETURNING public.items.id, public.items.n, :"testdb".public.items.val, public.items.*;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = public.items_f.n + 2 WHERE public.items_f.id IN (6, 43) RETURNING public.items_f.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = public.items.n + 2 WHERE public.items.id IN (6, 43) RETURNING public.items.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = public.items_m.n + 2 WHERE public.items_m.id IN (6, 43) RETURNING public.items_m.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = public.items.n + 2 WHERE public.items.id IN (6, 43) RETURNING public.items.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = p.id * 100 FROM picks p JOIN picks r ON r.id = p.id WHERE public.items_f.id = p.id AND p.id IN (7, 44);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = p.id * 100 FROM picks p JOIN picks r ON r.id = p.id WHERE public.items.id = p.id AND p.id IN (7, 44);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = p.id * 100 FROM picks p JOIN picks r ON r.id = p.id WHERE public.items_m.id = p.id AND p.id IN (7, 44);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = p.id * 100 FROM picks p JOIN picks r ON r.id = p.id WHERE public.items.id = p.id AND p.id IN (7, 44);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = (SELECT count(*) FROM picks p WHERE p.id < public.items_f.id) WHERE EXISTS (SELECT 1 FROM picks p WHERE p.id = public.items_f.id AND p.id IN (8, 45));
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = (SELECT count(*) FROM picks p WHERE p.id < public.items.id) WHERE EXISTS (SELECT 1 FROM picks p WHERE p.id = public.items.id AND p.id IN (8, 45));
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = (SELECT count(*) FROM picks p WHERE p.id < public.items_m.id) WHERE EXISTS (SELECT 1 FROM picks p WHERE p.id = public.items_m.id AND p.id IN (8, 45));
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = (SELECT count(*) FROM picks p WHERE p.id < public.items.id) WHERE EXISTS (SELECT 1 FROM picks p WHERE p.id = public.items.id AND p.id IN (8, 45));
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET val = public.items_f.val || 'd' WHERE public.items_f.id IN (SELECT p.id FROM picks p WHERE p.id = public.items_f.n AND p.id IN (9, 46)) RETURNING public.items_f.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'd' WHERE public.items.id IN (SELECT p.id FROM picks p WHERE p.id = public.items.n AND p.id IN (9, 46)) RETURNING public.items.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET val = public.items_m.val || 'd' WHERE public.items_m.id IN (SELECT p.id FROM picks p WHERE p.id = public.items_m.n AND p.id IN (9, 46)) RETURNING public.items_m.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET val = public.items.val || 'd' WHERE public.items.id IN (SELECT p.id FROM picks p WHERE p.id = public.items.n AND p.id IN (9, 46)) RETURNING public.items.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_f WHERE public.items_f.id IN (SELECT p.id FROM picks p WHERE p.id = public.items_f.id AND p.id = 10) RETURNING public.items_f.val, :"testdb".public.items_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE public.items.id IN (SELECT p.id FROM picks p WHERE p.id = public.items.id AND p.id = 10) RETURNING public.items.val, :"testdb".public.items.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_m WHERE public.items_m.id IN (SELECT p.id FROM picks p WHERE p.id = public.items_m.id AND p.id = 10) RETURNING public.items_m.val, :"testdb".public.items_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE public.items.id IN (SELECT p.id FROM picks p WHERE p.id = public.items.id AND p.id = 10) RETURNING public.items.val, :"testdb".public.items.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_f USING picks p WHERE p.id = public.items_f.id AND p.id IN (11, 47);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM public.items USING picks p WHERE p.id = public.items.id AND p.id IN (11, 47);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_m USING picks p WHERE p.id = public.items_m.id AND p.id IN (11, 47);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items USING picks p WHERE p.id = public.items.id AND p.id IN (11, 47);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_f WHERE :"testdb".public.items_f.id = 12;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE :"testdb".public.items.id = 12;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_m WHERE :"testdb".public.items_m.id = 12;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE :"testdb".public.items.id = 12;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_f VALUES (13, 'x', 5), (14, 'y', 5), (80, 'z', 5) ON CONFLICT (id) DO UPDATE SET n = public.items_f.n + EXCLUDED.n, val = public.items_f.val || EXCLUDED.val WHERE public.items_f.id <> 14 RETURNING public.items_f.id, public.items_f.n, public.items_f.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (13, 'x', 5), (14, 'y', 5), (80, 'z', 5) ON CONFLICT (id) DO UPDATE SET n = public.items.n + EXCLUDED.n, val = public.items.val || EXCLUDED.val WHERE public.items.id <> 14 RETURNING public.items.id, public.items.n, public.items.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_m VALUES (13, 'x', 5), (14, 'y', 5), (80, 'z', 5) ON CONFLICT (id) DO UPDATE SET n = public.items_m.n + EXCLUDED.n, val = public.items_m.val || EXCLUDED.val WHERE public.items_m.id <> 14 RETURNING public.items_m.id, public.items_m.n, public.items_m.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (13, 'x', 5), (14, 'y', 5), (80, 'z', 5) ON CONFLICT (id) DO UPDATE SET n = public.items.n + EXCLUDED.n, val = public.items.val || EXCLUDED.val WHERE public.items.id <> 14 RETURNING public.items.id, public.items.n, public.items.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_f VALUES (15, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = :"testdb".public.items_f.n + 1 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (15, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = :"testdb".public.items.n + 1 RETURNING n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_m VALUES (15, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = :"testdb".public.items_m.n + 1 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (15, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = :"testdb".public.items.n + 1 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_f VALUES (16, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = (SELECT max(p.id) FROM picks p WHERE p.id < public.items_f.id);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (16, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = (SELECT max(p.id) FROM picks p WHERE p.id < public.items.id);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_m VALUES (16, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = (SELECT max(p.id) FROM picks p WHERE p.id < public.items_m.id);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items VALUES (16, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = (SELECT max(p.id) FROM picks p WHERE p.id < public.items.id);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (INSERT INTO public.items_f VALUES (17, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = public.items_f.n + 100 RETURNING public.items_f.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH u AS (INSERT INTO public.items VALUES (17, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = public.items.n + 100 RETURNING public.items.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (INSERT INTO public.items_m VALUES (17, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = public.items_m.n + 100 RETURNING public.items_m.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (INSERT INTO public.items VALUES (17, 'w', 1) ON CONFLICT (id) DO UPDATE SET n = public.items.n + 100 RETURNING public.items.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (UPDATE public.items_f SET n = public.items_f.n + 1 WHERE public.items_f.id = 18 RETURNING public.items_f.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
WITH u AS (UPDATE public.items SET n = public.items.n + 1 WHERE public.items.id = 18 RETURNING public.items.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (UPDATE public.items_m SET n = public.items_m.n + 1 WHERE public.items_m.id = 18 RETURNING public.items_m.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
WITH u AS (UPDATE public.items SET n = public.items.n + 1 WHERE public.items.id = 18 RETURNING public.items.n) SELECT n FROM u;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (19, 1), (20, 2), (48, 3)) v(k, x) ON public.items_f.id = v.k WHEN MATCHED AND public.items_f.n <> 20 THEN UPDATE SET n = public.items_f.n + v.x, val = public.items_f.val || 'm';
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (19, 1), (20, 2), (48, 3)) v(k, x) ON public.items.id = v.k WHEN MATCHED AND public.items.n <> 20 THEN UPDATE SET n = public.items.n + v.x, val = public.items.val || 'm';
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (19, 1), (20, 2), (48, 3)) v(k, x) ON public.items_m.id = v.k WHEN MATCHED AND public.items_m.n <> 20 THEN UPDATE SET n = public.items_m.n + v.x, val = public.items_m.val || 'm';
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (19, 1), (20, 2), (48, 3)) v(k, x) ON public.items.id = v.k WHEN MATCHED AND public.items.n <> 20 THEN UPDATE SET n = public.items.n + v.x, val = public.items.val || 'm';
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (21), (49)) v(k) ON public.items_f.id = v.k WHEN MATCHED AND public.items_f.val <> '' THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (21), (49)) v(k) ON public.items.id = v.k WHEN MATCHED AND public.items.val <> '' THEN DELETE;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (21), (49)) v(k) ON public.items_m.id = v.k WHEN MATCHED AND public.items_m.val <> '' THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (21), (49)) v(k) ON public.items.id = v.k WHEN MATCHED AND public.items.val <> '' THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (22, 3)) v(k, x) ON public.items_f.id = v.k WHEN MATCHED THEN UPDATE SET n = :"testdb".public.items_f.n * v.x RETURNING public.items_f.id, public.items_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (22, 3)) v(k, x) ON public.items.id = v.k WHEN MATCHED THEN UPDATE SET n = :"testdb".public.items.n * v.x RETURNING public.items.id, public.items.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (22, 3)) v(k, x) ON public.items_m.id = v.k WHEN MATCHED THEN UPDATE SET n = :"testdb".public.items_m.n * v.x RETURNING public.items_m.id, public.items_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (22, 3)) v(k, x) ON public.items.id = v.k WHEN MATCHED THEN UPDATE SET n = :"testdb".public.items.n * v.x RETURNING public.items.id, public.items.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (23, 1)) v(k, x) ON public.items_f.id = v.k AND public.items_f.n < (SELECT max(p.id) FROM picks p WHERE p.id > public.items_f.id) WHEN MATCHED THEN UPDATE SET n = public.items_f.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (23, 1)) v(k, x) ON public.items.id = v.k AND public.items.n < (SELECT max(p.id) FROM picks p WHERE p.id > public.items.id) WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (23, 1)) v(k, x) ON public.items_m.id = v.k AND public.items_m.n < (SELECT max(p.id) FROM picks p WHERE p.id > public.items_m.id) WHEN MATCHED THEN UPDATE SET n = public.items_m.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (23, 1)) v(k, x) ON public.items.id = v.k AND public.items.n < (SELECT max(p.id) FROM picks p WHERE p.id > public.items.id) WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (24, 1), (81, 2)) v(k, x) ON public.items_f.id = v.k WHEN MATCHED THEN UPDATE SET n = public.items_f.n + v.x WHEN NOT MATCHED THEN INSERT VALUES (v.k, 'new', v.x);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (24, 1), (81, 2)) v(k, x) ON public.items.id = v.k WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x WHEN NOT MATCHED THEN INSERT VALUES (v.k, 'new', v.x);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (24, 1), (81, 2)) v(k, x) ON public.items_m.id = v.k WHEN MATCHED THEN UPDATE SET n = public.items_m.n + v.x WHEN NOT MATCHED THEN INSERT VALUES (v.k, 'new', v.x);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (24, 1), (81, 2)) v(k, x) ON public.items.id = v.k WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x WHEN NOT MATCHED THEN INSERT VALUES (v.k, 'new', v.x);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = (SELECT count(*) FROM other.items WHERE other.items.id < public.items_f.id) WHERE public.items_f.id IN (25, 50);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = (SELECT count(*) FROM other.items WHERE other.items.id < public.items.id) WHERE public.items.id IN (25, 50);
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = (SELECT count(*) FROM other.items WHERE other.items.id < public.items_m.id) WHERE public.items_m.id IN (25, 50);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = (SELECT count(*) FROM other.items WHERE other.items.id < public.items.id) WHERE public.items.id IN (25, 50);
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_f WHERE EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items_f.id AND other.items.id = 26) RETURNING public.items_f.id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items.id AND other.items.id = 26) RETURNING public.items.id;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items_m WHERE EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items_m.id AND other.items.id = 26) RETURNING public.items_m.id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM public.items WHERE EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items.id AND other.items.id = 26) RETURNING public.items.id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f AS t SET n = t.n + 1 WHERE t.id = 27 RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items AS t SET n = t.n + 1 WHERE t.id = 27 RETURNING t.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m AS t SET n = t.n + 1 WHERE t.id = 27 RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items AS t SET n = t.n + 1 WHERE t.id = 27 RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f AS t SET n = public.items_f.n + 1 WHERE t.id = 28;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items AS t SET n = public.items.n + 1 WHERE t.id = 28;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m AS t SET n = public.items_m.n + 1 WHERE t.id = 28;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items AS t SET n = public.items.n + 1 WHERE t.id = 28;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = n + 1 WHERE id = 29 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = n + 1 WHERE id = 29 RETURNING n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = n + 1 WHERE id = 29 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = n + 1 WHERE id = 29 RETURNING n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = 0 FROM other.items WHERE other.items.id = public.items_f.id AND other.items.id IN (30, 51) RETURNING public.items_f.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = 0 FROM other.items WHERE other.items.id = public.items.id AND other.items.id IN (30, 51) RETURNING public.items.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = 0 FROM other.items WHERE other.items.id = public.items_m.id AND other.items.id IN (30, 51) RETURNING public.items_m.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = 0 FROM other.items WHERE other.items.id = public.items.id AND other.items.id IN (30, 51) RETURNING public.items.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f USING (VALUES (31, 1)) v(k, x) ON public.items_f.id = v.k AND EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items_f.id) WHEN MATCHED THEN UPDATE SET n = public.items_f.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (31, 1)) v(k, x) ON public.items.id = v.k AND EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items.id) WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m USING (VALUES (31, 1)) v(k, x) ON public.items_m.id = v.k AND EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items_m.id) WHEN MATCHED THEN UPDATE SET n = public.items_m.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items USING (VALUES (31, 1)) v(k, x) ON public.items.id = v.k AND EXISTS (SELECT 1 FROM other.items WHERE other.items.id = public.items.id) WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_f AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = t.n + EXCLUDED.n RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.items AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = t.n + EXCLUDED.n RETURNING t.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_m AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = t.n + EXCLUDED.n RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = t.n + EXCLUDED.n RETURNING t.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_f AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.items_f.n + 1;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.items AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.items.n + 1;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items_m AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.items_m.n + 1;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.items AS t VALUES (32, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.items.n + 1;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_f AS t USING (VALUES (33, 1)) v(k, x) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = t.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.items AS t USING (VALUES (33, 1)) v(k, x) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = t.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items_m AS t USING (VALUES (33, 1)) v(k, x) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = t.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.items AS t USING (VALUES (33, 1)) v(k, x) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = t.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_f SET n = n + 1 WHERE id = 34 RETURNING old.n, new.n, public.items_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.items SET n = n + 1 WHERE id = 34 RETURNING old.n, new.n, public.items.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items_m SET n = n + 1 WHERE id = 34 RETURNING old.n, new.n, public.items_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.items SET n = n + 1 WHERE id = 34 RETURNING old.n, new.n, public.items.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.items ORDER BY 1;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE public.items SET val = public.items.val || 'a' WHERE public.items.id IN (1, 2) OR public.items.n = 41$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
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
SELECT pg_temp.plan_shape($rb$UPDATE public.items SET val = public.items.val || 'a' WHERE public.items.id IN (1, 2) OR public.items.n = 41$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE public.items SET val = public.items.val || 'c' WHERE public.items.id = 4$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE public.items SET n = public.items.n + 2 WHERE public.items.id IN (6, 43) RETURNING public.items.val$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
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
SELECT pg_temp.plan_shape($rb$MERGE INTO public.items USING (VALUES (19, 1)) v(k, x) ON public.items.id = v.k WHEN MATCHED THEN UPDATE SET n = public.items.n + v.x$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE public.items SET n = (SELECT count(*) FROM other.items WHERE other.items.id < public.items.id) WHERE public.items.id IN (25, 50)$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.iv_f VALUES (35, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.iv_f.n + EXCLUDED.n WHERE public.iv_f.id > 0 RETURNING public.iv_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO public.iv VALUES (35, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.iv.n + EXCLUDED.n WHERE public.iv.id > 0 RETURNING public.iv.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.iv_m VALUES (35, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.iv_m.n + EXCLUDED.n WHERE public.iv_m.id > 0 RETURNING public.iv_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO public.iv VALUES (35, 'x', 5) ON CONFLICT (id) DO UPDATE SET n = public.iv.n + EXCLUDED.n WHERE public.iv.id > 0 RETURNING public.iv.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.iv_f SET n = public.iv_f.n + 1 WHERE public.iv_f.id IN (36, 52) RETURNING public.iv_f.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE public.iv SET n = public.iv.n + 1 WHERE public.iv.id IN (36, 52) RETURNING public.iv.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.iv_m SET n = public.iv_m.n + 1 WHERE public.iv_m.id IN (36, 52) RETURNING public.iv_m.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE public.iv SET n = public.iv.n + 1 WHERE public.iv.id IN (36, 52) RETURNING public.iv.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.iv_f USING (VALUES (37, 1)) v(k, x) ON public.iv_f.id = v.k WHEN MATCHED THEN UPDATE SET n = public.iv_f.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO public.iv USING (VALUES (37, 1)) v(k, x) ON public.iv.id = v.k WHEN MATCHED THEN UPDATE SET n = public.iv.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.iv_m USING (VALUES (37, 1)) v(k, x) ON public.iv_m.id = v.k WHEN MATCHED THEN UPDATE SET n = public.iv_m.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO public.iv USING (VALUES (37, 1)) v(k, x) ON public.iv.id = v.k WHEN MATCHED THEN UPDATE SET n = public.iv.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM public.iv ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_f SET val = other.goods_f.val || 'a' WHERE other.goods_f.id IN (1, 2) OR other.goods_f.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE other.goods SET val = other.goods.val || 'a' WHERE other.goods.id IN (1, 2) OR other.goods.n = 41;
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_m SET val = other.goods_m.val || 'a' WHERE other.goods_m.id IN (1, 2) OR other.goods_m.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods SET val = other.goods.val || 'a' WHERE other.goods.id IN (1, 2) OR other.goods.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_f SET n = :"testdb".other.goods_f.n + 1 WHERE other.goods_f.id = 3 RETURNING other.goods_f.id, other.goods_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE other.goods SET n = :"testdb".other.goods.n + 1 WHERE other.goods.id = 3 RETURNING other.goods.id, other.goods.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_m SET n = :"testdb".other.goods_m.n + 1 WHERE other.goods_m.id = 3 RETURNING other.goods_m.id, other.goods_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods SET n = :"testdb".other.goods.n + 1 WHERE other.goods.id = 3 RETURNING other.goods.id, other.goods.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_f SET n = p.id FROM picks p WHERE other.goods_f.id = p.id AND p.id IN (4, 42) RETURNING other.goods_f.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE other.goods SET n = p.id FROM picks p WHERE other.goods.id = p.id AND p.id IN (4, 42) RETURNING other.goods.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods_m SET n = p.id FROM picks p WHERE other.goods_m.id = p.id AND p.id IN (4, 42) RETURNING other.goods_m.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE other.goods SET n = p.id FROM picks p WHERE other.goods.id = p.id AND p.id IN (4, 42) RETURNING other.goods.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM other.goods_f WHERE other.goods_f.id IN (5, 43) RETURNING other.goods_f.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM other.goods WHERE other.goods.id IN (5, 43) RETURNING other.goods.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM other.goods_m WHERE other.goods_m.id IN (5, 43) RETURNING other.goods_m.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM other.goods WHERE other.goods.id IN (5, 43) RETURNING other.goods.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO other.goods_f VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = other.goods_f.n + EXCLUDED.n WHERE other.goods_f.id > 0 RETURNING other.goods_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO other.goods VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = other.goods.n + EXCLUDED.n WHERE other.goods.id > 0 RETURNING other.goods.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO other.goods_m VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = other.goods_m.n + EXCLUDED.n WHERE other.goods_m.id > 0 RETURNING other.goods_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO other.goods VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = other.goods.n + EXCLUDED.n WHERE other.goods.id > 0 RETURNING other.goods.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods_f USING (VALUES (7, 1), (44, 2)) v(k, x) ON other.goods_f.id = v.k WHEN MATCHED THEN UPDATE SET n = other.goods_f.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO other.goods USING (VALUES (7, 1), (44, 2)) v(k, x) ON other.goods.id = v.k WHEN MATCHED THEN UPDATE SET n = other.goods.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods_m USING (VALUES (7, 1), (44, 2)) v(k, x) ON other.goods_m.id = v.k WHEN MATCHED THEN UPDATE SET n = other.goods_m.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods USING (VALUES (7, 1), (44, 2)) v(k, x) ON other.goods.id = v.k WHEN MATCHED THEN UPDATE SET n = other.goods.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods_f USING (VALUES (8)) v(k) ON :"testdb".other.goods_f.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO other.goods USING (VALUES (8)) v(k) ON :"testdb".other.goods.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'f';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods_m USING (VALUES (8)) v(k) ON :"testdb".other.goods_m.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO other.goods USING (VALUES (8)) v(k) ON :"testdb".other.goods.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM other.goods ORDER BY 1;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE other.goods SET val = other.goods.val || 'a' WHERE other.goods.id IN (1, 2) OR other.goods.n = 41$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_f SET val = shelf.boxes_f.val || 'a' WHERE shelf.boxes_f.id IN (1, 2) OR shelf.boxes_f.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET val = shelf.boxes.val || 'a' WHERE shelf.boxes.id IN (1, 2) OR shelf.boxes.n = 41;
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_m SET val = shelf.boxes_m.val || 'a' WHERE shelf.boxes_m.id IN (1, 2) OR shelf.boxes_m.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET val = shelf.boxes.val || 'a' WHERE shelf.boxes.id IN (1, 2) OR shelf.boxes.n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_f SET n = :"testdb".shelf.boxes_f.n + 1 WHERE shelf.boxes_f.id = 3 RETURNING shelf.boxes_f.id, shelf.boxes_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET n = :"testdb".shelf.boxes.n + 1 WHERE shelf.boxes.id = 3 RETURNING shelf.boxes.id, shelf.boxes.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_m SET n = :"testdb".shelf.boxes_m.n + 1 WHERE shelf.boxes_m.id = 3 RETURNING shelf.boxes_m.id, shelf.boxes_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET n = :"testdb".shelf.boxes.n + 1 WHERE shelf.boxes.id = 3 RETURNING shelf.boxes.id, shelf.boxes.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_f SET n = p.id FROM picks p WHERE shelf.boxes_f.id = p.id AND p.id IN (4, 42) RETURNING shelf.boxes_f.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET n = p.id FROM picks p WHERE shelf.boxes.id = p.id AND p.id IN (4, 42) RETURNING shelf.boxes.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes_m SET n = p.id FROM picks p WHERE shelf.boxes_m.id = p.id AND p.id IN (4, 42) RETURNING shelf.boxes_m.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE shelf.boxes SET n = p.id FROM picks p WHERE shelf.boxes.id = p.id AND p.id IN (4, 42) RETURNING shelf.boxes.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM shelf.boxes_f WHERE shelf.boxes_f.id IN (5, 43) RETURNING shelf.boxes_f.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM shelf.boxes WHERE shelf.boxes.id IN (5, 43) RETURNING shelf.boxes.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM shelf.boxes_m WHERE shelf.boxes_m.id IN (5, 43) RETURNING shelf.boxes_m.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM shelf.boxes WHERE shelf.boxes.id IN (5, 43) RETURNING shelf.boxes.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO shelf.boxes_f VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = shelf.boxes_f.n + EXCLUDED.n WHERE shelf.boxes_f.id > 0 RETURNING shelf.boxes_f.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO shelf.boxes VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = shelf.boxes.n + EXCLUDED.n WHERE shelf.boxes.id > 0 RETURNING shelf.boxes.n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO shelf.boxes_m VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = shelf.boxes_m.n + EXCLUDED.n WHERE shelf.boxes_m.id > 0 RETURNING shelf.boxes_m.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO shelf.boxes VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = shelf.boxes.n + EXCLUDED.n WHERE shelf.boxes.id > 0 RETURNING shelf.boxes.n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes_f USING (VALUES (7, 1), (44, 2)) v(k, x) ON shelf.boxes_f.id = v.k WHEN MATCHED THEN UPDATE SET n = shelf.boxes_f.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes USING (VALUES (7, 1), (44, 2)) v(k, x) ON shelf.boxes.id = v.k WHEN MATCHED THEN UPDATE SET n = shelf.boxes.n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes_m USING (VALUES (7, 1), (44, 2)) v(k, x) ON shelf.boxes_m.id = v.k WHEN MATCHED THEN UPDATE SET n = shelf.boxes_m.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes USING (VALUES (7, 1), (44, 2)) v(k, x) ON shelf.boxes.id = v.k WHEN MATCHED THEN UPDATE SET n = shelf.boxes.n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes_f USING (VALUES (8)) v(k) ON :"testdb".shelf.boxes_f.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_f ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes USING (VALUES (8)) v(k) ON :"testdb".shelf.boxes.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'f';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes_m USING (VALUES (8)) v(k) ON :"testdb".shelf.boxes_m.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes_m ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO shelf.boxes USING (VALUES (8)) v(k) ON :"testdb".shelf.boxes.id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shelf.boxes ORDER BY 1;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE shelf.boxes SET val = shelf.boxes.val || 'a' WHERE shelf.boxes.id IN (1, 2) OR shelf.boxes.n = 41$rb$) AS shape;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_f" SET val = "Odd Schema"."Odd Items_f".val || 'a' WHERE "Odd Schema"."Odd Items_f".id IN (1, 2) OR "Odd Schema"."Odd Items_f".n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET val = "Odd Schema"."Odd Items".val || 'a' WHERE "Odd Schema"."Odd Items".id IN (1, 2) OR "Odd Schema"."Odd Items".n = 41;
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_m" SET val = "Odd Schema"."Odd Items_m".val || 'a' WHERE "Odd Schema"."Odd Items_m".id IN (1, 2) OR "Odd Schema"."Odd Items_m".n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET val = "Odd Schema"."Odd Items".val || 'a' WHERE "Odd Schema"."Odd Items".id IN (1, 2) OR "Odd Schema"."Odd Items".n = 41;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_f" SET n = :"testdb"."Odd Schema"."Odd Items_f".n + 1 WHERE "Odd Schema"."Odd Items_f".id = 3 RETURNING "Odd Schema"."Odd Items_f".id, "Odd Schema"."Odd Items_f".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET n = :"testdb"."Odd Schema"."Odd Items".n + 1 WHERE "Odd Schema"."Odd Items".id = 3 RETURNING "Odd Schema"."Odd Items".id, "Odd Schema"."Odd Items".n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_m" SET n = :"testdb"."Odd Schema"."Odd Items_m".n + 1 WHERE "Odd Schema"."Odd Items_m".id = 3 RETURNING "Odd Schema"."Odd Items_m".id, "Odd Schema"."Odd Items_m".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET n = :"testdb"."Odd Schema"."Odd Items".n + 1 WHERE "Odd Schema"."Odd Items".id = 3 RETURNING "Odd Schema"."Odd Items".id, "Odd Schema"."Odd Items".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_f" SET n = p.id FROM picks p WHERE "Odd Schema"."Odd Items_f".id = p.id AND p.id IN (4, 42) RETURNING "Odd Schema"."Odd Items_f".n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET n = p.id FROM picks p WHERE "Odd Schema"."Odd Items".id = p.id AND p.id IN (4, 42) RETURNING "Odd Schema"."Odd Items".n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items_m" SET n = p.id FROM picks p WHERE "Odd Schema"."Odd Items_m".id = p.id AND p.id IN (4, 42) RETURNING "Odd Schema"."Odd Items_m".n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE "Odd Schema"."Odd Items" SET n = p.id FROM picks p WHERE "Odd Schema"."Odd Items".id = p.id AND p.id IN (4, 42) RETURNING "Odd Schema"."Odd Items".n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM "Odd Schema"."Odd Items_f" WHERE "Odd Schema"."Odd Items_f".id IN (5, 43) RETURNING "Odd Schema"."Odd Items_f".val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM "Odd Schema"."Odd Items" WHERE "Odd Schema"."Odd Items".id IN (5, 43) RETURNING "Odd Schema"."Odd Items".val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM "Odd Schema"."Odd Items_m" WHERE "Odd Schema"."Odd Items_m".id IN (5, 43) RETURNING "Odd Schema"."Odd Items_m".val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM "Odd Schema"."Odd Items" WHERE "Odd Schema"."Odd Items".id IN (5, 43) RETURNING "Odd Schema"."Odd Items".val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO "Odd Schema"."Odd Items_f" VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = "Odd Schema"."Odd Items_f".n + EXCLUDED.n WHERE "Odd Schema"."Odd Items_f".id > 0 RETURNING "Odd Schema"."Odd Items_f".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
INSERT INTO "Odd Schema"."Odd Items" VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = "Odd Schema"."Odd Items".n + EXCLUDED.n WHERE "Odd Schema"."Odd Items".id > 0 RETURNING "Odd Schema"."Odd Items".n;
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO "Odd Schema"."Odd Items_m" VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = "Odd Schema"."Odd Items_m".n + EXCLUDED.n WHERE "Odd Schema"."Odd Items_m".id > 0 RETURNING "Odd Schema"."Odd Items_m".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
INSERT INTO "Odd Schema"."Odd Items" VALUES (6, 'x', 9) ON CONFLICT (id) DO UPDATE SET n = "Odd Schema"."Odd Items".n + EXCLUDED.n WHERE "Odd Schema"."Odd Items".id > 0 RETURNING "Odd Schema"."Odd Items".n;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items_f" USING (VALUES (7, 1), (44, 2)) v(k, x) ON "Odd Schema"."Odd Items_f".id = v.k WHEN MATCHED THEN UPDATE SET n = "Odd Schema"."Odd Items_f".n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items" USING (VALUES (7, 1), (44, 2)) v(k, x) ON "Odd Schema"."Odd Items".id = v.k WHEN MATCHED THEN UPDATE SET n = "Odd Schema"."Odd Items".n + v.x;
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items_m" USING (VALUES (7, 1), (44, 2)) v(k, x) ON "Odd Schema"."Odd Items_m".id = v.k WHEN MATCHED THEN UPDATE SET n = "Odd Schema"."Odd Items_m".n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items" USING (VALUES (7, 1), (44, 2)) v(k, x) ON "Odd Schema"."Odd Items".id = v.k WHEN MATCHED THEN UPDATE SET n = "Odd Schema"."Odd Items".n + v.x;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items_f" USING (VALUES (8)) v(k) ON :"testdb"."Odd Schema"."Odd Items_f".id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_f" ORDER BY 1;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items" USING (VALUES (8)) v(k) ON :"testdb"."Odd Schema"."Odd Items".id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'f';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items_m" USING (VALUES (8)) v(k) ON :"testdb"."Odd Schema"."Odd Items_m".id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items_m" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
MERGE INTO "Odd Schema"."Odd Items" USING (VALUES (8)) v(k) ON :"testdb"."Odd Schema"."Odd Items".id = v.k WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM "Odd Schema"."Odd Items" ORDER BY 1;
\c
SET rowbranch.branch = 'main';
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
SELECT pg_temp.plan_shape($rb$UPDATE "Odd Schema"."Odd Items" SET val = "Odd Schema"."Odd Items".val || 'a' WHERE "Odd Schema"."Odd Items".id IN (1, 2) OR "Odd Schema"."Odd Items".n = 41$rb$) AS shape;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP VIEW iv, iv_m, iv_f;
DROP TABLE picks, other.items, items_m, items_f, other.goods_m, other.goods_f, boxes_m, boxes_f, "Odd Schema"."Odd Items_m", "Odd Schema"."Odd Items_f", items, other.goods, boxes, "Odd Schema"."Odd Items";
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA other, shelf, "Odd Schema";
ALTER DATABASE :"testdb" RESET search_path;
