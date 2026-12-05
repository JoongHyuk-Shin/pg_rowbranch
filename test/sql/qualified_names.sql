\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
INSERT INTO shop SELECT k, k, 'n' || k FROM generate_series(1, 60) k;
CREATE TABLE twin (id int PRIMARY KEY, qty int, note text);
INSERT INTO twin SELECT k, k, 'n' || k FROM generate_series(1, 60) k;
CREATE TABLE fork (id int PRIMARY KEY, qty int, note text);
INSERT INTO fork SELECT k, k, 'n' || k FROM generate_series(1, 60) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
UPDATE public.twin SET note = public.twin.note || 'q' WHERE id = 1 OR id = 2;
\c
SET client_min_messages = warning;
UPDATE public.shop SET note = public.shop.note || 'q' WHERE id = 1 OR id = 2;
\c
SET client_min_messages = warning;
UPDATE public.twin SET qty = public.twin.qty + 1 WHERE public.twin.id = 3 RETURNING public.twin.id, public.twin.qty;
\c
SET client_min_messages = warning;
UPDATE public.shop SET qty = public.shop.qty + 1 WHERE public.shop.id = 3 RETURNING public.shop.id, public.shop.qty;
\c
SET client_min_messages = warning;
UPDATE twin SET note = twin.note || 'r' WHERE twin.id = 5 RETURNING twin.note;
\c
SET client_min_messages = warning;
UPDATE shop SET note = shop.note || 'r' WHERE shop.id = 5 RETURNING shop.note;
\c
SET client_min_messages = warning;
DELETE FROM public.twin WHERE public.twin.id = 4 RETURNING public.twin.note;
\c
SET client_min_messages = warning;
DELETE FROM public.shop WHERE public.shop.id = 4 RETURNING public.shop.note;
\c
SET client_min_messages = warning;
INSERT INTO public.twin VALUES (70, 1, 'new') RETURNING public.twin.id, public.twin.note;
\c
SET client_min_messages = warning;
INSERT INTO public.shop VALUES (70, 1, 'new') RETURNING public.shop.id, public.shop.note;
\c
SET client_min_messages = warning;
INSERT INTO public.twin VALUES (6, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = public.twin.qty + EXCLUDED.qty RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO public.shop VALUES (6, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = public.shop.qty + EXCLUDED.qty RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE public.twin SET qty = v.x FROM (VALUES (7, 70)) v(k, x) WHERE public.twin.id = v.k RETURNING public.twin.qty;
\c
SET client_min_messages = warning;
UPDATE public.shop SET qty = v.x FROM (VALUES (7, 70)) v(k, x) WHERE public.shop.id = v.k RETURNING public.shop.qty;
\c
SET client_min_messages = warning;
DELETE FROM public.twin USING (VALUES (8)) v(k) WHERE public.twin.id = v.k RETURNING public.twin.id;
\c
SET client_min_messages = warning;
DELETE FROM public.shop USING (VALUES (8)) v(k) WHERE public.shop.id = v.k RETURNING public.shop.id;
\c
SET client_min_messages = warning;
MERGE INTO public.twin USING (VALUES (9, 1)) v(k, x) ON public.twin.id = v.k WHEN MATCHED THEN UPDATE SET qty = public.twin.qty + v.x;
\c
SET client_min_messages = warning;
MERGE INTO public.shop USING (VALUES (9, 1)) v(k, x) ON public.shop.id = v.k WHEN MATCHED THEN UPDATE SET qty = public.shop.qty + v.x;
\c
SET client_min_messages = warning;
SELECT public.twin.id, public.twin.note FROM public.twin WHERE public.twin.id < 4 ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT public.shop.id, public.shop.note FROM public.shop WHERE public.shop.id < 4 ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT id, qty, note FROM twin WHERE id < 12 OR id > 59 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, qty, note FROM shop WHERE id < 12 OR id > 59 ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE public.fork SET note = public.fork.note || 'q' WHERE id = 1 OR id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE public.shop SET note = public.shop.note || 'q' WHERE id = 1 OR id = 2;
\c
SET client_min_messages = warning;
UPDATE public.fork SET qty = public.fork.qty + 1 WHERE public.fork.id = 3 RETURNING public.fork.id, public.fork.qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE public.shop SET qty = public.shop.qty + 1 WHERE public.shop.id = 3 RETURNING public.shop.id, public.shop.qty;
\c
SET client_min_messages = warning;
UPDATE fork SET note = fork.note || 'r' WHERE fork.id = 5 RETURNING fork.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET note = shop.note || 'r' WHERE shop.id = 5 RETURNING shop.note;
\c
SET client_min_messages = warning;
DELETE FROM public.fork WHERE public.fork.id = 4 RETURNING public.fork.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM public.shop WHERE public.shop.id = 4 RETURNING public.shop.note;
\c
SET client_min_messages = warning;
INSERT INTO public.fork VALUES (70, 1, 'new') RETURNING public.fork.id, public.fork.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO public.shop VALUES (70, 1, 'new') RETURNING public.shop.id, public.shop.note;
\c
SET client_min_messages = warning;
INSERT INTO public.fork VALUES (6, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = public.fork.qty + EXCLUDED.qty RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO public.shop VALUES (6, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = public.shop.qty + EXCLUDED.qty RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE public.fork SET qty = v.x FROM (VALUES (7, 70)) v(k, x) WHERE public.fork.id = v.k RETURNING public.fork.qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE public.shop SET qty = v.x FROM (VALUES (7, 70)) v(k, x) WHERE public.shop.id = v.k RETURNING public.shop.qty;
\c
SET client_min_messages = warning;
DELETE FROM public.fork USING (VALUES (8)) v(k) WHERE public.fork.id = v.k RETURNING public.fork.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM public.shop USING (VALUES (8)) v(k) WHERE public.shop.id = v.k RETURNING public.shop.id;
\c
SET client_min_messages = warning;
MERGE INTO public.fork USING (VALUES (9, 1)) v(k, x) ON public.fork.id = v.k WHEN MATCHED THEN UPDATE SET qty = public.fork.qty + v.x;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO public.shop USING (VALUES (9, 1)) v(k, x) ON public.shop.id = v.k WHEN MATCHED THEN UPDATE SET qty = public.shop.qty + v.x;
\c
SET client_min_messages = warning;
SELECT public.fork.id, public.fork.note FROM public.fork WHERE public.fork.id < 4 ORDER BY 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT public.shop.id, public.shop.note FROM public.shop WHERE public.shop.id < 4 ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT id, qty, note FROM fork WHERE id < 12 OR id > 59 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, qty, note FROM shop WHERE id < 12 OR id > 59 ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, fork, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
