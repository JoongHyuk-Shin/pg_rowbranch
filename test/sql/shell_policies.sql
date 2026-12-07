\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
SET client_min_messages = warning;
DROP DATABASE IF EXISTS rb_policies;
DROP ROLE IF EXISTS rb_pol_bob;
DROP ROLE IF EXISTS rb_pol_carol;
CREATE DATABASE rb_policies;
CREATE ROLE rb_pol_bob LOGIN;
CREATE ROLE rb_pol_carol LOGIN;
\c rb_policies :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (body text);
GRANT ALL ON seen TO PUBLIC;
GRANT CREATE ON SCHEMA public TO rb_pol_bob;
CREATE TABLE items (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO rb_pol_bob, rb_pol_carol \;
ALTER TABLE items ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own_rows ON items USING (owner = current_user) WITH CHECK (owner = current_user) \;
CREATE POLICY carol_reads ON items FOR SELECT TO rb_pol_carol USING (true) \;
INSERT INTO items VALUES (1, 'rb_pol_bob', 'b1'), (2, 'rb_pol_bob', 'b2'), (3, 'rb_pol_carol', 'c3'), (5, 'dave', 'd5');
CREATE TABLE plain_main (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE, DELETE ON plain_main TO rb_pol_bob, rb_pol_carol \;
ALTER TABLE plain_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own_rows ON plain_main USING (owner = current_user) WITH CHECK (owner = current_user) \;
CREATE POLICY carol_reads ON plain_main FOR SELECT TO rb_pol_carol USING (true) \;
INSERT INTO plain_main VALUES (1, 'rb_pol_bob', 'b1'), (2, 'rb_pol_bob', 'b2'), (3, 'rb_pol_carol', 'c3'), (5, 'dave', 'd5');
CREATE TABLE notes (id int PRIMARY KEY, owner text NOT NULL, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON notes TO rb_pol_bob \;
ALTER TABLE notes ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON notes FOR SELECT USING (owner = current_user) \;
CREATE POLICY adds ON notes FOR INSERT WITH CHECK (true) \;
CREATE POLICY changes ON notes FOR UPDATE USING (true) WITH CHECK (true) \;
INSERT INTO notes VALUES (1, 'rb_pol_bob', 'n1');
CREATE TABLE notes_plain_main (id int PRIMARY KEY, owner text NOT NULL, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON notes_plain_main TO rb_pol_bob \;
ALTER TABLE notes_plain_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON notes_plain_main FOR SELECT USING (owner = current_user) \;
CREATE POLICY adds ON notes_plain_main FOR INSERT WITH CHECK (true) \;
CREATE POLICY changes ON notes_plain_main FOR UPDATE USING (true) WITH CHECK (true) \;
INSERT INTO notes_plain_main VALUES (1, 'rb_pol_bob', 'n1');
CREATE TABLE notes_plain_f (id int PRIMARY KEY, owner text NOT NULL, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON notes_plain_f TO rb_pol_bob \;
ALTER TABLE notes_plain_f ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON notes_plain_f FOR SELECT USING (owner = current_user) \;
CREATE POLICY adds ON notes_plain_f FOR INSERT WITH CHECK (true) \;
CREATE POLICY changes ON notes_plain_f FOR UPDATE USING (true) WITH CHECK (true) \;
INSERT INTO notes_plain_f VALUES (1, 'rb_pol_bob', 'n1');
CREATE TABLE marks (id int PRIMARY KEY, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON marks TO rb_pol_bob \;
ALTER TABLE marks ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON marks FOR SELECT USING (true) \;
CREATE POLICY adds ON marks FOR INSERT WITH CHECK (body <> 'u') \;
CREATE POLICY changes ON marks FOR UPDATE USING (true) WITH CHECK (body <> 'i') \;
INSERT INTO marks VALUES (1, 'm1');
CREATE TABLE marks_plain_main (id int PRIMARY KEY, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON marks_plain_main TO rb_pol_bob \;
ALTER TABLE marks_plain_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON marks_plain_main FOR SELECT USING (true) \;
CREATE POLICY adds ON marks_plain_main FOR INSERT WITH CHECK (body <> 'u') \;
CREATE POLICY changes ON marks_plain_main FOR UPDATE USING (true) WITH CHECK (body <> 'i') \;
INSERT INTO marks_plain_main VALUES (1, 'm1');
CREATE TABLE marks_plain_f (id int PRIMARY KEY, body text NOT NULL) \;
GRANT SELECT, INSERT, UPDATE ON marks_plain_f TO rb_pol_bob \;
ALTER TABLE marks_plain_f ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON marks_plain_f FOR SELECT USING (true) \;
CREATE POLICY adds ON marks_plain_f FOR INSERT WITH CHECK (body <> 'u') \;
CREATE POLICY changes ON marks_plain_f FOR UPDATE USING (true) WITH CHECK (body <> 'i') \;
INSERT INTO marks_plain_f VALUES (1, 'm1');
CREATE TABLE tags (id int PRIMARY KEY, tag text UNIQUE, owner text NOT NULL DEFAULT current_user) \;
GRANT SELECT, INSERT, UPDATE ON tags TO rb_pol_bob \;
ALTER TABLE tags ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own_rows ON tags USING (owner = current_user) WITH CHECK (owner = current_user) \;
INSERT INTO tags VALUES (1, 'a', 'rb_pol_bob'), (5, 'e', 'dave');
CREATE TABLE tags_plain_main (id int PRIMARY KEY, tag text UNIQUE, owner text NOT NULL DEFAULT current_user) \;
GRANT SELECT, INSERT, UPDATE ON tags_plain_main TO rb_pol_bob \;
ALTER TABLE tags_plain_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own_rows ON tags_plain_main USING (owner = current_user) WITH CHECK (owner = current_user) \;
INSERT INTO tags_plain_main VALUES (1, 'a', 'rb_pol_bob'), (5, 'e', 'dave');
CREATE TABLE tags_plain_f (id int PRIMARY KEY, tag text UNIQUE, owner text NOT NULL DEFAULT current_user) \;
GRANT SELECT, INSERT, UPDATE ON tags_plain_f TO rb_pol_bob \;
ALTER TABLE tags_plain_f ENABLE ROW LEVEL SECURITY \;
CREATE POLICY own_rows ON tags_plain_f USING (owner = current_user) WITH CHECK (owner = current_user) \;
INSERT INTO tags_plain_f VALUES (1, 'a', 'rb_pol_bob'), (5, 'e', 'dave');
CREATE TABLE ticks (id int PRIMARY KEY, a int NOT NULL, note text) \;
CREATE SEQUENCE ticks_seq \;
GRANT SELECT, INSERT, UPDATE ON ticks TO rb_pol_bob \;
GRANT USAGE ON SEQUENCE ticks_seq TO rb_pol_bob \;
ALTER TABLE ticks ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON ticks FOR SELECT USING (true) \;
CREATE POLICY adds ON ticks FOR INSERT WITH CHECK (a < 1000) \;
CREATE POLICY changes ON ticks FOR UPDATE USING (a < 100) WITH CHECK (a < 120) \;
INSERT INTO ticks SELECT k, 10, 'n' FROM generate_series(1, 5) k UNION ALL SELECT 20, 500, 'hidden';
CREATE TABLE ticks_plain_main (id int PRIMARY KEY, a int NOT NULL, note text) \;
CREATE SEQUENCE ticks_plain_main_seq \;
GRANT SELECT, INSERT, UPDATE ON ticks_plain_main TO rb_pol_bob \;
GRANT USAGE ON SEQUENCE ticks_plain_main_seq TO rb_pol_bob \;
ALTER TABLE ticks_plain_main ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON ticks_plain_main FOR SELECT USING (true) \;
CREATE POLICY adds ON ticks_plain_main FOR INSERT WITH CHECK (a < 1000) \;
CREATE POLICY changes ON ticks_plain_main FOR UPDATE USING (a < 100) WITH CHECK (a < 120) \;
INSERT INTO ticks_plain_main SELECT k, 10, 'n' FROM generate_series(1, 5) k UNION ALL SELECT 20, 500, 'hidden';
CREATE TABLE ticks_plain_f (id int PRIMARY KEY, a int NOT NULL, note text) \;
CREATE SEQUENCE ticks_plain_f_seq \;
GRANT SELECT, INSERT, UPDATE ON ticks_plain_f TO rb_pol_bob \;
GRANT USAGE ON SEQUENCE ticks_plain_f_seq TO rb_pol_bob \;
ALTER TABLE ticks_plain_f ENABLE ROW LEVEL SECURITY \;
CREATE POLICY reads ON ticks_plain_f FOR SELECT USING (true) \;
CREATE POLICY adds ON ticks_plain_f FOR INSERT WITH CHECK (a < 1000) \;
CREATE POLICY changes ON ticks_plain_f FOR UPDATE USING (a < 100) WITH CHECK (a < 120) \;
INSERT INTO ticks_plain_f SELECT k, 10, 'n' FROM generate_series(1, 5) k UNION ALL SELECT 20, 500, 'hidden';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('notes');
SELECT rowbranch.enable('marks');
SELECT rowbranch.enable('tags');
SELECT rowbranch.enable('ticks');
SELECT rowbranch.create_branch('f');
CREATE TABLE plain_f (LIKE plain_main INCLUDING ALL);
INSERT INTO plain_f SELECT * FROM plain_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON plain_f TO rb_pol_bob, rb_pol_carol;
ALTER TABLE plain_f ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON plain_f USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON plain_f FOR SELECT TO rb_pol_carol USING (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE items SET body = body || '-main' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE plain_main SET body = body || '-main' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (1, 'up1') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (1, 'up1') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET body = 'y';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET body = 'y';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'rb_pol_carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'rb_pol_carol';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
WITH u AS (INSERT INTO items (id, body) VALUES (5, 'cte') ON CONFLICT (id) DO UPDATE SET body = 'cte' RETURNING id) SELECT count(*) FROM u;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
WITH u AS (INSERT INTO plain_main (id, body) VALUES (5, 'cte') ON CONFLICT (id) DO UPDATE SET body = 'cte' RETURNING id) SELECT count(*) FROM u;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.peek(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS $$ BEGIN INSERT INTO public.seen VALUES ($1); RETURN true; END $$ \;
     SELECT count(*) FROM items WHERE pg_temp.peek(body) \; WITH gone AS (DELETE FROM public.seen RETURNING body) SELECT string_agg(body, ',' ORDER BY body) FROM gone;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.peek(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS $$ BEGIN INSERT INTO public.seen VALUES ($1); RETURN true; END $$ \;
     SELECT count(*) FROM plain_main WHERE pg_temp.peek(body) \; WITH gone AS (DELETE FROM public.seen RETURNING body) SELECT string_agg(body, ',' ORDER BY body) FROM gone;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine WITH (security_invoker = true) AS SELECT * FROM items \; SELECT string_agg(id::text, ',' ORDER BY id) FROM mine;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine WITH (security_invoker = true) AS SELECT * FROM plain_main \; SELECT string_agg(id::text, ',' ORDER BY id) FROM mine;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE VIEW bobs_items_main WITH (security_invoker = true) AS SELECT * FROM items;
GRANT SELECT ON bobs_items_main TO rb_pol_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW owners_items_main AS SELECT * FROM items;
GRANT SELECT, INSERT, UPDATE, DELETE ON owners_items_main TO rb_pol_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE VIEW bobs_plain_main_main WITH (security_invoker = true) AS SELECT * FROM plain_main;
GRANT SELECT ON bobs_plain_main_main TO rb_pol_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW owners_plain_main_main AS SELECT * FROM plain_main;
GRANT SELECT, INSERT, UPDATE, DELETE ON owners_plain_main_main TO rb_pol_bob;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
SELECT string_agg(id::text, ',' ORDER BY id) FROM bobs_items_main;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
SELECT string_agg(id::text, ',' ORDER BY id) FROM bobs_plain_main_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
SELECT string_agg(id::text, ',' ORDER BY id) FROM owners_items_main;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
SELECT string_agg(id::text, ',' ORDER BY id) FROM owners_plain_main_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO owners_items_main VALUES (6, 'rb_pol_carol', 'o6') RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO owners_plain_main_main VALUES (6, 'rb_pol_carol', 'o6') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE owners_items_main SET body = 'o3' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE owners_plain_main_main SET body = 'o3' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
DELETE FROM owners_items_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
DELETE FROM owners_plain_main_main WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (7, 'rb_pol_carol', 'x');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main VALUES (7, 'rb_pol_carol', 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE items SET owner = 'rb_pol_carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE plain_main SET owner = 'rb_pol_carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
COPY items (id, body) FROM STDIN;
\.
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
COPY plain_main (id, body) FROM STDIN;
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes VALUES (2, 'rb_pol_carol', 'x') RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes_plain_main VALUES (2, 'rb_pol_carol', 'x') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes VALUES (3, 'rb_pol_carol', 'x') \; SELECT count(*) FROM notes;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes_plain_main VALUES (3, 'rb_pol_carol', 'x') \; SELECT count(*) FROM notes_plain_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_main SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING WITH (OLD AS o) o.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_main SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING WITH (OLD AS o) o.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET body = 'n2' WHERE id = 1 RETURNING WITH (OLD AS o) o.body, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_main SET body = 'n2' WHERE id = 1 RETURNING WITH (OLD AS o) o.body, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM items \; DELETE FROM mine WHERE id IN (1, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM plain_main \; DELETE FROM mine WHERE id IN (1, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM items \; UPDATE mine SET body = 'v' WHERE id IN (2, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM plain_main \; UPDATE mine SET body = 'v' WHERE id IN (2, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE items SET body = body || '-f' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE plain_f SET body = body || '-f' WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (1, 'up1') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (1, 'up1') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET body = 'y';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET body = 'y';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'rb_pol_carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'rb_pol_carol';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f VALUES (1, 'rb_pol_carol', 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
WITH u AS (INSERT INTO items (id, body) VALUES (5, 'cte') ON CONFLICT (id) DO UPDATE SET body = 'cte' RETURNING id) SELECT count(*) FROM u;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
WITH u AS (INSERT INTO plain_f (id, body) VALUES (5, 'cte') ON CONFLICT (id) DO UPDATE SET body = 'cte' RETURNING id) SELECT count(*) FROM u;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.peek(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS $$ BEGIN INSERT INTO public.seen VALUES ($1); RETURN true; END $$ \;
     SELECT count(*) FROM items WHERE pg_temp.peek(body) \; WITH gone AS (DELETE FROM public.seen RETURNING body) SELECT string_agg(body, ',' ORDER BY body) FROM gone;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.peek(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS $$ BEGIN INSERT INTO public.seen VALUES ($1); RETURN true; END $$ \;
     SELECT count(*) FROM plain_f WHERE pg_temp.peek(body) \; WITH gone AS (DELETE FROM public.seen RETURNING body) SELECT string_agg(body, ',' ORDER BY body) FROM gone;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine WITH (security_invoker = true) AS SELECT * FROM items \; SELECT string_agg(id::text, ',' ORDER BY id) FROM mine;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine WITH (security_invoker = true) AS SELECT * FROM plain_f \; SELECT string_agg(id::text, ',' ORDER BY id) FROM mine;
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE VIEW bobs_items_f WITH (security_invoker = true) AS SELECT * FROM items;
GRANT SELECT ON bobs_items_f TO rb_pol_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW owners_items_f AS SELECT * FROM items;
GRANT SELECT, INSERT, UPDATE, DELETE ON owners_items_f TO rb_pol_bob;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE VIEW bobs_plain_f_f WITH (security_invoker = true) AS SELECT * FROM plain_f;
GRANT SELECT ON bobs_plain_f_f TO rb_pol_carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW owners_plain_f_f AS SELECT * FROM plain_f;
GRANT SELECT, INSERT, UPDATE, DELETE ON owners_plain_f_f TO rb_pol_bob;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
SELECT string_agg(id::text, ',' ORDER BY id) FROM bobs_items_f;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
SELECT string_agg(id::text, ',' ORDER BY id) FROM bobs_plain_f_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
SELECT string_agg(id::text, ',' ORDER BY id) FROM owners_items_f;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
SELECT string_agg(id::text, ',' ORDER BY id) FROM owners_plain_f_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO owners_items_f VALUES (6, 'rb_pol_carol', 'o6') RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO owners_plain_f_f VALUES (6, 'rb_pol_carol', 'o6') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE owners_items_f SET body = 'o3' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE owners_plain_f_f SET body = 'o3' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
DELETE FROM owners_items_f WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
DELETE FROM owners_plain_f_f WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (7, 'rb_pol_carol', 'x');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f VALUES (7, 'rb_pol_carol', 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE items SET owner = 'rb_pol_carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE plain_f SET owner = 'rb_pol_carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
COPY items (id, body) FROM STDIN;
\.
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
COPY plain_f (id, body) FROM STDIN;
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes VALUES (2, 'rb_pol_carol', 'x') RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes_plain_f VALUES (2, 'rb_pol_carol', 'x') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes VALUES (3, 'rb_pol_carol', 'x') \; SELECT count(*) FROM notes;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO notes_plain_f VALUES (3, 'rb_pol_carol', 'x') \; SELECT count(*) FROM notes_plain_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_f SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING WITH (OLD AS o) o.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_f SET owner = 'rb_pol_carol' WHERE id = 1 RETURNING WITH (OLD AS o) o.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes SET body = 'n2' WHERE id = 1 RETURNING WITH (OLD AS o) o.body, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
UPDATE notes_plain_f SET body = 'n2' WHERE id = 1 RETURNING WITH (OLD AS o) o.body, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM items \; DELETE FROM mine WHERE id IN (1, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM plain_f \; DELETE FROM mine WHERE id IN (1, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM items \; UPDATE mine SET body = 'v' WHERE id IN (2, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE TEMP VIEW mine AS SELECT * FROM plain_f \; UPDATE mine SET body = 'v' WHERE id IN (2, 3, 5) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_main_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') RETURNING a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_main VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_main_seq') RETURNING a;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_main_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_main_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (30, 500, 'new') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') RETURNING a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_main VALUES (30, 500, 'new') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_main_seq') RETURNING a;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_main_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_main_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200, note = nextval('ticks_seq')::text;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_main VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200, note = nextval('ticks_plain_main_seq')::text;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_main_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_main_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.looks(v int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN PERFORM nextval('ticks_seq'); RETURN v < 5; END $$ \; INSERT INTO ticks VALUES (20, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') WHERE pg_temp.looks(ticks.a);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.looks(v int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN PERFORM nextval('ticks_plain_main_seq'); RETURN v < 5; END $$ \; INSERT INTO ticks_plain_main VALUES (20, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_main_seq') WHERE pg_temp.looks(ticks_plain_main.a);
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_main_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_main_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.costly(v int) RETURNS boolean LANGUAGE plpgsql COST 1000000 AS $$ BEGIN RETURN v < 5; END $$ \; INSERT INTO ticks VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 WHERE pg_temp.costly(ticks.a) \;
     SELECT a FROM ticks WHERE id = 5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.costly(v int) RETURNS boolean LANGUAGE plpgsql COST 1000000 AS $$ BEGIN RETURN v < 5; END $$ \; INSERT INTO ticks_plain_main VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 WHERE pg_temp.costly(ticks_plain_main.a) \;
     SELECT a FROM ticks_plain_main WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_main_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_f_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') RETURNING a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_f VALUES (1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_f_seq') RETURNING a;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_f_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_f_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (30, 500, 'new') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') RETURNING a;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_f VALUES (30, 500, 'new') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_f_seq') RETURNING a;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_f_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_f_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200, note = nextval('ticks_seq')::text;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO ticks_plain_f VALUES (3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200, note = nextval('ticks_plain_f_seq')::text;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_f_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_f_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.looks(v int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN PERFORM nextval('ticks_seq'); RETURN v < 5; END $$ \; INSERT INTO ticks VALUES (20, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_seq') WHERE pg_temp.looks(ticks.a);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.looks(v int) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN PERFORM nextval('ticks_plain_f_seq'); RETURN v < 5; END $$ \; INSERT INTO ticks_plain_f VALUES (20, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('ticks_plain_f_seq') WHERE pg_temp.looks(ticks_plain_f.a);
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_f_seq;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_seq', 1, false);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT setval('ticks_plain_f_seq', 1, false);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.costly(v int) RETURNS boolean LANGUAGE plpgsql COST 1000000 AS $$ BEGIN RETURN v < 5; END $$ \; INSERT INTO ticks VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 WHERE pg_temp.costly(ticks.a) \;
     SELECT a FROM ticks WHERE id = 5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
CREATE FUNCTION pg_temp.costly(v int) RETURNS boolean LANGUAGE plpgsql COST 1000000 AS $$ BEGIN RETURN v < 5; END $$ \; INSERT INTO ticks_plain_f VALUES (5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 WHERE pg_temp.costly(ticks_plain_f.a) \;
     SELECT a FROM ticks_plain_f WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_seq;
\c
SET client_min_messages = warning;
SELECT CASE WHEN is_called THEN last_value ELSE 0 END FROM ticks_plain_f_seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (5, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (5, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (1)) s(x) ON s.x = 1 WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_main t USING (VALUES (1)) s(x) ON s.x = 1 WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN DELETE
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN DELETE
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
WITH m AS (MERGE INTO items t USING (VALUES (2, 'm2'), (40, 'm40')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)
     RETURNING merge_action() AS act, t.id, t.owner, t.body) SELECT string_agg(concat_ws(':', act, id, owner, body), ' ' ORDER BY id) FROM m;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
WITH m AS (MERGE INTO plain_main t USING (VALUES (2, 'm2'), (40, 'm40')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)
     RETURNING merge_action() AS act, t.id, t.owner, t.body) SELECT string_agg(concat_ws(':', act, id, owner, body), ' ' ORDER BY id) FROM m;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (5, 'm5')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_main t USING (VALUES (5, 'm5')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (41, 'rb_pol_bob', 'forged')) s(id, owner, body) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_main t USING (VALUES (41, 'rb_pol_bob', 'forged')) s(id, owner, body) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'rb_pol_carol'
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'x');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_main t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'rb_pol_carol'
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (2), (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || '+' RETURNING t.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_main t USING (VALUES (2), (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || '+' RETURNING t.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks t USING (VALUES (1, 'u'), (9, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body) \;
     SELECT string_agg(id || body, ',' ORDER BY id) FROM marks;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks_plain_main t USING (VALUES (1, 'u'), (9, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body) \;
     SELECT string_agg(id || body, ',' ORDER BY id) FROM marks_plain_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks t USING (VALUES (1, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks_plain_main t USING (VALUES (1, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (2, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (2, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'y');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main VALUES (2, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'y');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT 'rb_pol_carol', 'y');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_main (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT 'rb_pol_carol', 'y');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags VALUES (7, 'g', 'rb_pol_carol') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_main VALUES (7, 'g', 'rb_pol_carol') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags (id, tag) VALUES (9, 'e') ON CONFLICT (tag) DO NOTHING RETURNING id \; SELECT count(*) FROM tags;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_main (id, tag) VALUES (9, 'e') ON CONFLICT (tag) DO NOTHING RETURNING id \; SELECT count(*) FROM tags_plain_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags (id, tag) VALUES (8, 'h') ON CONFLICT (tag) DO NOTHING RETURNING id, owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_main (id, tag) VALUES (8, 'h') ON CONFLICT (tag) DO NOTHING RETURNING id, owner;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE items SET owner = 'rb_pol_bob' WHERE id = 3;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE plain_main SET owner = 'rb_pol_bob' WHERE id = 3;
COMMIT;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (5, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (5, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (1)) s(x) ON s.x = 1 WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_f t USING (VALUES (1)) s(x) ON s.x = 1 WHEN MATCHED THEN DELETE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = current_user, body = s.body
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN DELETE
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (2, 'hers')) s(id, body) ON t.id = s.id WHEN MATCHED THEN DELETE
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
WITH m AS (MERGE INTO items t USING (VALUES (2, 'm2'), (40, 'm40')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)
     RETURNING merge_action() AS act, t.id, t.owner, t.body) SELECT string_agg(concat_ws(':', act, id, owner, body), ' ' ORDER BY id) FROM m;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
WITH m AS (MERGE INTO plain_f t USING (VALUES (2, 'm2'), (40, 'm40')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body)
     RETURNING merge_action() AS act, t.id, t.owner, t.body) SELECT string_agg(concat_ws(':', act, id, owner, body), ' ' ORDER BY id) FROM m;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (5, 'm5')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_f t USING (VALUES (5, 'm5')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO items t USING (VALUES (41, 'rb_pol_bob', 'forged')) s(id, owner, body) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_carol;
MERGE INTO plain_f t USING (VALUES (41, 'rb_pol_bob', 'forged')) s(id, owner, body) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.owner, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'rb_pol_carol'
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'x');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_f t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET owner = 'rb_pol_carol'
     WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO items t USING (VALUES (2), (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || '+' RETURNING t.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO plain_f t USING (VALUES (2), (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || '+' RETURNING t.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks t USING (VALUES (1, 'u'), (9, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body) \;
     SELECT string_agg(id || body, ',' ORDER BY id) FROM marks;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks_plain_f t USING (VALUES (1, 'u'), (9, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body) \;
     SELECT string_agg(id || body, ',' ORDER BY id) FROM marks_plain_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks t USING (VALUES (1, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
MERGE INTO marks_plain_f t USING (VALUES (1, 'i')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = s.body WHEN NOT MATCHED THEN INSERT (id, body) VALUES (s.id, s.body);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (2, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub') RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (5, 'q') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'sub');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items VALUES (2, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'y');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f VALUES (2, 'rb_pol_carol', 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT current_user::text, 'y');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT 'rb_pol_carol', 'y');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO plain_f (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET (owner, body) = (SELECT 'rb_pol_carol', 'y');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags VALUES (7, 'g', 'rb_pol_carol') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_f VALUES (7, 'g', 'rb_pol_carol') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags (id, tag) VALUES (9, 'e') ON CONFLICT (tag) DO NOTHING RETURNING id \; SELECT count(*) FROM tags;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_f (id, tag) VALUES (9, 'e') ON CONFLICT (tag) DO NOTHING RETURNING id \; SELECT count(*) FROM tags_plain_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags (id, tag) VALUES (8, 'h') ON CONFLICT (tag) DO NOTHING RETURNING id, owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION rb_pol_bob;
INSERT INTO tags_plain_f (id, tag) VALUES (8, 'h') ON CONFLICT (tag) DO NOTHING RETURNING id, owner;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE items SET owner = 'rb_pol_bob' WHERE id = 3;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE plain_f SET owner = 'rb_pol_bob' WHERE id = 3;
COMMIT;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM items;
\c
SET client_min_messages = warning;
SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM plain_main;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM items;
\c
SET client_min_messages = warning;
SELECT string_agg(id || ':' || owner || ':' || body, ' ' ORDER BY id) FROM plain_f;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_policies;
DROP OWNED BY rb_pol_bob, rb_pol_carol;
DROP ROLE rb_pol_bob, rb_pol_carol;
