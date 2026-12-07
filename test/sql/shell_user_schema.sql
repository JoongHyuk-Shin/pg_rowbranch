\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_user_schema;
DROP ROLE IF EXISTS rb_us_eve;
CREATE DATABASE rb_user_schema;
CREATE ROLE rb_us_eve;
\c rb_user_schema :"boot"
SELECT quote_ident(current_user) = quote_ident(:'boot') AS owner_is_boot;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SCHEMA rb_us_eve \; CREATE TABLE rb_us_eve.src (a text) \; INSERT INTO rb_us_eve.src VALUES ('eve') \;
CREATE FUNCTION rb_us_eve.pick() RETURNS text LANGUAGE sql AS $$ SELECT 'eve' $$ \; GRANT SELECT ON rb_us_eve.src TO rb_us_eve;
CREATE SCHEMA :"boot" \; CREATE TABLE :"boot".src (a text) \; INSERT INTO :"boot".src VALUES ('owner') \;
CREATE FUNCTION :"boot".pick() RETURNS text LANGUAGE sql AS $$ SELECT 'owner' $$ \; GRANT SELECT ON :"boot".src TO rb_us_eve;
CREATE SCHEMA rb_us_hidden \; CREATE TABLE rb_us_hidden.src (a text) \; INSERT INTO rb_us_hidden.src VALUES ('hidden') \;
CREATE FUNCTION rb_us_hidden.pick() RETURNS text LANGUAGE sql AS $$ SELECT 'hidden' $$ \; GRANT SELECT ON rb_us_hidden.src TO rb_us_eve;
GRANT USAGE ON SCHEMA rb_us_eve, :"boot" TO rb_us_eve;
CREATE TABLE public.us_shop (id int PRIMARY KEY, code int UNIQUE, tag text) \;
INSERT INTO public.us_shop VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c') \;
CREATE VIEW public.us_shop_v AS SELECT id, code, tag FROM public.us_shop \;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.us_shop, public.us_shop_v TO rb_us_eve;
CREATE TABLE public.us_main (id int PRIMARY KEY, code int UNIQUE, tag text) \;
INSERT INTO public.us_main VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c') \;
CREATE VIEW public.us_main_v AS SELECT id, code, tag FROM public.us_main \;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.us_main, public.us_main_v TO rb_us_eve;
CREATE TABLE public.us_f (id int PRIMARY KEY, code int UNIQUE, tag text) \;
INSERT INTO public.us_f VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c') \;
CREATE VIEW public.us_f_v AS SELECT id, code, tag FROM public.us_f \;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.us_f, public.us_f_v TO rb_us_eve;
SELECT rowbranch.enable('public.us_shop');
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_main SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_main SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_main VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_main_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  UPDATE public.us_shop SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  UPDATE public.us_main SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  MERGE INTO public.us_shop m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  MERGE INTO public.us_main m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  WITH w AS (INSERT INTO public.us_shop SELECT 20, 200, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag) SELECT tag FROM w;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  WITH w AS (INSERT INTO public.us_main SELECT 20, 200, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag) SELECT tag FROM w;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  WITH w AS (UPDATE public.us_shop SET tag = (SELECT a FROM src) || '+' WHERE id = 20 RETURNING tag) SELECT tag FROM w;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  WITH w AS (UPDATE public.us_main SET tag = (SELECT a FROM src) || '+' WHERE id = 20 RETURNING tag) SELECT tag FROM w;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; UPDATE public.us_shop SET tag = pick() WHERE id = 12 RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; UPDATE public.us_main SET tag = pick() WHERE id = 12 RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; INSERT INTO public.us_shop SELECT 21, 210, a FROM src ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; INSERT INTO public.us_main SELECT 21, 210, a FROM src ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  CREATE TEMP TABLE src AS SELECT 'temp'::text AS a \; UPDATE public.us_shop SET tag = (SELECT a FROM src) WHERE id = 1 RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  CREATE TEMP TABLE src AS SELECT 'temp'::text AS a \; UPDATE public.us_main SET tag = (SELECT a FROM src) WHERE id = 1 RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET ROLE rb_us_eve \; SET search_path = "$user", public, pg_temp \; CREATE TEMP TABLE src AS SELECT 'temp'::text AS a \; INSERT INTO public.us_shop SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '#' RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public, pg_temp \; CREATE TEMP TABLE src AS SELECT 'temp'::text AS a \; INSERT INTO public.us_main SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '#' RETURNING tag;
\c
SET rowbranch.branch = 'main';
SET search_path = "$user", public \; PREPARE p AS INSERT INTO public.us_shop SELECT 30, 300, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag \; EXECUTE p \; SET ROLE rb_us_eve \; EXECUTE p;
\c
SET search_path = "$user", public \; PREPARE p AS INSERT INTO public.us_main SELECT 30, 300, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag \; EXECUTE p \; SET ROLE rb_us_eve \; EXECUTE p;
\c
SET rowbranch.branch = 'main';
SET search_path = "$user", public \; PREPARE p AS UPDATE public.us_shop SET tag = (SELECT a FROM src) || '*' WHERE id = 30 RETURNING tag \; EXECUTE p \; SET ROLE rb_us_eve \; EXECUTE p;
\c
SET search_path = "$user", public \; PREPARE p AS UPDATE public.us_main SET tag = (SELECT a FROM src) || '*' WHERE id = 30 RETURNING tag \; EXECUTE p \; SET ROLE rb_us_eve \; EXECUTE p;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_f SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_f VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_shop_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  INSERT INTO public.us_f_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  UPDATE public.us_shop SET tag = (SELECT a FROM src) || '!' WHERE id = 1009 RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  UPDATE public.us_f SET tag = (SELECT a FROM src) || '!' WHERE id = 1009 RETURNING tag;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  DELETE FROM public.us_shop WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  DELETE FROM public.us_f WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; INSERT INTO public.us_shop VALUES (2, 22, 'y') ON CONFLICT (id) DO UPDATE SET tag = pick() || '%' RETURNING tag;
\c
SET ROLE rb_us_eve \; SET search_path = rb_us_hidden, "$user", public \; INSERT INTO public.us_f VALUES (2, 22, 'y') ON CONFLICT (id) DO UPDATE SET tag = pick() || '%' RETURNING tag;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  MERGE INTO public.us_shop m USING (SELECT a FROM src) s ON m.id = 2 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SET ROLE rb_us_eve \; SET search_path = "$user", public \;  MERGE INTO public.us_f m USING (SELECT a FROM src) s ON m.id = 2 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;
\c
SELECT id, code, tag FROM us_shop ORDER BY id;
\c
SELECT id, code, tag FROM us_main ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, code, tag FROM us_shop WHERE id = 2 OR id > 1000 ORDER BY id;
\c
SELECT id, code, tag FROM us_f WHERE id = 2 OR id > 1000 ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_user_schema;
DROP OWNED BY rb_us_eve;
DROP ROLE rb_us_eve;
