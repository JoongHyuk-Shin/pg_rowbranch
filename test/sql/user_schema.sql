\set VERBOSITY sqlstate
SELECT current_user AS boot \gset
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE eve;
CREATE SCHEMA eve;
CREATE SCHEMA :"boot";
CREATE TABLE eve.src (a text);
INSERT INTO eve.src VALUES ('eve');
CREATE TABLE :"boot".src (a text);
INSERT INTO :"boot".src VALUES ('postgres');
CREATE FUNCTION eve.pick() RETURNS text LANGUAGE sql AS $$ SELECT 'eve' $$;
CREATE FUNCTION :"boot".pick() RETURNS text LANGUAGE sql AS $$ SELECT 'postgres' $$;
GRANT USAGE ON SCHEMA eve, :"boot" TO eve;
GRANT SELECT ON eve.src, :"boot".src TO eve;
CREATE TABLE public.shop (id int PRIMARY KEY, code int UNIQUE, tag text);
INSERT INTO public.shop VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
GRANT SELECT, INSERT, UPDATE, DELETE ON public.shop TO eve;
CREATE TABLE public.twin (id int PRIMARY KEY, code int UNIQUE, tag text);
INSERT INTO public.twin VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
GRANT SELECT, INSERT, UPDATE, DELETE ON public.twin TO eve;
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
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET client_min_messages = warning;
CREATE VIEW public.twin_v AS SELECT id, code, tag FROM public.twin; GRANT SELECT, INSERT, UPDATE ON public.twin_v TO eve;
\c
SET client_min_messages = warning;
CREATE VIEW public.shop_v AS SELECT id, code, tag FROM public.shop; GRANT SELECT, INSERT, UPDATE ON public.shop_v TO eve;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.twin_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE eve; SET search_path = "$user", public; INSERT INTO public.shop_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; UPDATE public.twin SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; UPDATE public.shop SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; DELETE FROM public.twin WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE eve; SET search_path = "$user", public; DELETE FROM public.shop WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; MERGE INTO public.twin m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SET client_min_messages = warning;
SET ROLE eve; SET search_path = "$user", public; MERGE INTO public.shop m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
DROP VIEW twin_v, shop_v;
DROP TABLE eve.src, twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION eve.pick();
DROP SCHEMA eve;
DROP TABLE :"boot".src;
DROP FUNCTION :"boot".pick();
DROP SCHEMA :"boot";
DROP OWNED BY eve;
DROP ROLE eve;
