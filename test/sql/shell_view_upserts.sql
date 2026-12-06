\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_view_upserts;
CREATE DATABASE rb_view_upserts;
\c rb_view_upserts :"boot"
SET client_min_messages = warning;
\o /dev/null
DO $$ BEGIN CREATE ROLE rb_view_writer; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE rb_view_adder; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE rb_view_owner; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
DO $$ BEGIN CREATE ROLE rb_view_half; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock (id int PRIMARY KEY, email text UNIQUE, n int) \;
INSERT INTO stock VALUES (1, 'a@x', 1), (2, 'b@x', 2) \;
GRANT SELECT, INSERT ON stock TO rb_view_owner \;
GRANT SELECT (id, email), INSERT ON stock TO rb_view_half \;
CREATE VIEW stock_owned AS SELECT id, email FROM stock \; ALTER VIEW stock_owned OWNER TO rb_view_owner \;
CREATE VIEW stock_half AS SELECT id, email, n FROM stock \; ALTER VIEW stock_half OWNER TO rb_view_half \;
CREATE VIEW stock_wide AS SELECT id, email, n FROM stock \; ALTER VIEW stock_wide OWNER TO rb_view_owner \;
GRANT SELECT (id, email), INSERT ON stock_wide TO rb_view_half \;
CREATE VIEW stock_over AS SELECT id, email, n FROM stock_wide \; ALTER VIEW stock_over OWNER TO rb_view_half \;
GRANT SELECT, INSERT ON stock_owned, stock_half, stock_over TO rb_view_adder;
CREATE TABLE stock_p (id int PRIMARY KEY, email text UNIQUE, n int) \;
INSERT INTO stock_p VALUES (1, 'a@x', 1), (2, 'b@x', 2) \;
GRANT SELECT, INSERT ON stock_p TO rb_view_owner \;
GRANT SELECT (id, email), INSERT ON stock_p TO rb_view_half \;
CREATE VIEW stock_p_owned AS SELECT id, email FROM stock_p \; ALTER VIEW stock_p_owned OWNER TO rb_view_owner \;
CREATE VIEW stock_p_half AS SELECT id, email, n FROM stock_p \; ALTER VIEW stock_p_half OWNER TO rb_view_half \;
CREATE VIEW stock_p_wide AS SELECT id, email, n FROM stock_p \; ALTER VIEW stock_p_wide OWNER TO rb_view_owner \;
GRANT SELECT (id, email), INSERT ON stock_p_wide TO rb_view_half \;
CREATE VIEW stock_p_over AS SELECT id, email, n FROM stock_p_wide \; ALTER VIEW stock_p_over OWNER TO rb_view_half \;
GRANT SELECT, INSERT ON stock_p_owned, stock_p_half, stock_p_over TO rb_view_adder;
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('stock');
CREATE TABLE parts (id int PRIMARY KEY, code int UNIQUE, tag text) \;
INSERT INTO parts VALUES (1, 10, 'a'), (2, 20, 'b') \;
GRANT SELECT, INSERT ON parts TO rb_view_owner;
CREATE TABLE parts_p (id int PRIMARY KEY, code int UNIQUE, tag text) \;
INSERT INTO parts_p VALUES (1, 10, 'a'), (2, 20, 'b') \;
GRANT SELECT, INSERT ON parts_p TO rb_view_owner;
SELECT rowbranch.enable('parts');
CREATE VIEW parts_v AS SELECT * FROM parts \;
CREATE VIEW parts_owned AS SELECT * FROM parts \; ALTER VIEW parts_owned OWNER TO rb_view_owner \;
GRANT SELECT, INSERT ON parts_owned TO rb_view_adder;
CREATE VIEW parts_p_v AS SELECT * FROM parts_p \;
CREATE VIEW parts_p_owned AS SELECT * FROM parts_p \; ALTER VIEW parts_p_owned OWNER TO rb_view_owner \;
GRANT SELECT, INSERT ON parts_p_owned TO rb_view_adder;
CREATE TABLE items (id int PRIMARY KEY, email text NOT NULL UNIQUE, n int NOT NULL DEFAULT 0);
INSERT INTO items VALUES (1, 'a@x', 1), (2, 'b@x', 2), (3, 'c@x', -3);
CREATE VIEW live AS SELECT id, email, n FROM items WHERE n >= 0;
CREATE VIEW renamed AS SELECT id AS key, email AS mail, n AS amount FROM items WHERE n >= 0 WITH CHECK OPTION;
GRANT SELECT, INSERT, UPDATE ON live TO rb_view_writer;
GRANT SELECT, INSERT ON live TO rb_view_adder;
SELECT rowbranch.enable('items');
CREATE VIEW defaulted AS SELECT id, email, n FROM items;
ALTER VIEW defaulted ALTER COLUMN n SET DEFAULT 77;
CREATE VIEW partial AS SELECT email, id FROM items;
CREATE VIEW low AS SELECT id AS key, email, n FROM items WHERE n < 50;
CREATE VIEW low_pos AS SELECT key, email, n AS amount FROM low WHERE n >= 0 WITH CASCADED CHECK OPTION;
CREATE VIEW low_local AS SELECT key, email, n FROM low WHERE n >= 0 WITH LOCAL CHECK OPTION;
GRANT SELECT, INSERT, UPDATE ON low_pos TO rb_view_writer;
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_writer;
INSERT INTO live VALUES (2, 'b@x', 5) ON CONFLICT (id) DO UPDATE SET n = live.n + 1 RETURNING n;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_writer;
INSERT INTO live VALUES (20, 'b@x', 5) ON CONFLICT (email) DO UPDATE SET n = live.n + 1 RETURNING id, n;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_writer;
SELECT count(*) FROM items;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO live VALUES (2, 'b@x', 5) ON CONFLICT (id) DO UPDATE SET n = 9;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO live VALUES (10, 'k@x', 1) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO live VALUES (3, 'c@x', 1) ON CONFLICT (id) DO UPDATE SET n = 9;
\c
SET rowbranch.branch = 'f';
INSERT INTO live VALUES (3, 'c@x', 1) ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO renamed VALUES (11, 'r@x', 5) ON CONFLICT (key) DO UPDATE SET amount = 1 RETURNING *;
\c
SET rowbranch.branch = 'f';
INSERT INTO renamed VALUES (11, 'r@x', 5) ON CONFLICT (mail) DO UPDATE SET amount = renamed.amount + EXCLUDED.amount RETURNING key, amount;
\c
SET rowbranch.branch = 'f';
INSERT INTO renamed VALUES (11, 'r@x', -1) ON CONFLICT (key) DO UPDATE SET amount = EXCLUDED.amount;
\c
SET rowbranch.branch = 'f';
INSERT INTO defaulted (id, email) VALUES (12, 'd@x') ON CONFLICT (id) DO NOTHING RETURNING n;
\c
SET rowbranch.branch = 'f';
INSERT INTO defaulted VALUES (13, 'e@x', DEFAULT) ON CONFLICT DO NOTHING RETURNING n;
INSERT INTO defaulted (id, email) SELECT 14, 'g@x' ON CONFLICT (id) DO NOTHING RETURNING n;
\c
SET rowbranch.branch = 'f';
INSERT INTO partial VALUES ('p@x', 15) ON CONFLICT (id) DO NOTHING RETURNING *;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || email || ':' || n, ',' ORDER BY id) FROM items;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || email || ':' || n, ',' ORDER BY id) FROM items;
\c
SET rowbranch.branch = 'f';
INSERT INTO low_pos VALUES (4, 'n4@x', 70) ON CONFLICT (key) DO UPDATE SET amount = EXCLUDED.amount;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_writer;
INSERT INTO low_pos VALUES (4, 'n4@x', 7) ON CONFLICT (key) DO UPDATE SET amount = low_pos.amount + EXCLUDED.amount RETURNING key, amount;
\c
SET rowbranch.branch = 'f';
INSERT INTO low_pos VALUES (4, 'n4@x', 7) ON CONFLICT (key) DO UPDATE SET amount = low_pos.amount + EXCLUDED.amount RETURNING key, amount;
\c
SET rowbranch.branch = 'f';
INSERT INTO low_pos VALUES (3, 'c@x', 1) ON CONFLICT (key) DO UPDATE SET amount = 9;
\c
SET rowbranch.branch = 'f';
UPDATE items SET n = 60 WHERE id = 4;
INSERT INTO low_pos VALUES (4, 'n4@x', 1) ON CONFLICT (key) DO UPDATE SET amount = 9;
\c
SET rowbranch.branch = 'f';
INSERT INTO low_local VALUES (16, 'l@x', 70) ON CONFLICT (key) DO NOTHING RETURNING key, n;
\c
SET rowbranch.branch = 'f';
DO $$ DECLARE k int := 1; BEGIN INSERT INTO live VALUES (k, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live.n + 100; END $$;
SELECT n FROM items WHERE id = 1;
\c
PREPARE up AS INSERT INTO live VALUES ($1, 'a@x', 0) ON CONFLICT (id) DO UPDATE SET n = live.n + 1 RETURNING n;
EXECUTE up(1);
SET rowbranch.branch = 'f';
EXECUTE up(1);
RESET rowbranch.branch;
EXECUTE up(1);
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned VALUES (20, 'k2@x'), (1, 'a@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned VALUES (20, 'k2@x'), (1, 'a@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned SELECT 2000 + rowbranch_seen.n, rowbranch_seen.email || '2' FROM stock rowbranch_seen ON CONFLICT  DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned SELECT 2000 + rowbranch_seen.n, rowbranch_seen.email || '2' FROM stock_p rowbranch_seen ON CONFLICT  DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_half (id, email) VALUES (21, 'l2@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_half (id, email) VALUES (21, 'l2@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_over (id, email) VALUES (22, 'm2@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_over (id, email) VALUES (22, 'm2@x') ON CONFLICT  DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned VALUES (30, 'k3@x'), (1, 'a@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned VALUES (30, 'k3@x'), (1, 'a@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned SELECT 3000 + rowbranch_seen.n, rowbranch_seen.email || '3' FROM stock rowbranch_seen ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned SELECT 3000 + rowbranch_seen.n, rowbranch_seen.email || '3' FROM stock_p rowbranch_seen ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_half (id, email) VALUES (31, 'l3@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_half (id, email) VALUES (31, 'l3@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_over (id, email) VALUES (32, 'm3@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_over (id, email) VALUES (32, 'm3@x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned VALUES (40, 'k4@x'), (1, 'a@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned VALUES (40, 'k4@x'), (1, 'a@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_owned SELECT 4000 + rowbranch_seen.n, rowbranch_seen.email || '4' FROM stock rowbranch_seen ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_owned SELECT 4000 + rowbranch_seen.n, rowbranch_seen.email || '4' FROM stock_p rowbranch_seen ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_half (id, email) VALUES (41, 'l4@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_half (id, email) VALUES (41, 'l4@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_over (id, email) VALUES (42, 'm4@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_over (id, email) VALUES (42, 'm4@x') ON CONFLICT (email) DO NOTHING RETURNING id;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_half (id, email) VALUES (90, 'z@x'), (91, 'b@x') ON CONFLICT DO NOTHING;
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_half (id, email) VALUES (90, 'z@x'), (91, 'b@x') ON CONFLICT DO NOTHING;
\c
SET rowbranch.branch = 'f';
SET ROLE rb_view_adder;
INSERT INTO stock_half (id, email) VALUES (92, 'y@x') ON CONFLICT (id) DO UPDATE SET email = 'y@x';
\c
SET ROLE rb_view_adder;
INSERT INTO stock_p_half (id, email) VALUES (92, 'y@x') ON CONFLICT (id) DO UPDATE SET email = 'y@x';
\c
SET rowbranch.branch = 'f';
SELECT string_agg(s::text, ' ' ORDER BY id) FROM stock s;
\c
SELECT string_agg(s::text, ' ' ORDER BY id) FROM stock_p s;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_p_v VALUES (3, (SELECT 30), 'n') ON CONFLICT DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_v VALUES (3, (SELECT 30), 'n') ON CONFLICT DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO parts_v VALUES (3, (SELECT 30), 'n') ON CONFLICT DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_p_v VALUES (2, 21, (SELECT 'n')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_v VALUES (2, 21, (SELECT 'n')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO parts_v VALUES (2, 21, (SELECT 'n')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_p_v SELECT id, code, 'n' FROM src ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_v SELECT id, code, 'n' FROM src ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_v SELECT id, code, 'n' FROM src ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_p_v WITH src AS (SELECT 3 AS id, 20 AS code) SELECT id, code, 'n' FROM src ON CONFLICT (code) DO UPDATE SET tag = excluded.tag RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_v WITH src AS (SELECT 3 AS id, 20 AS code) SELECT id, code, 'n' FROM src ON CONFLICT (code) DO UPDATE SET tag = excluded.tag RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO parts_v WITH src AS (SELECT 3 AS id, 20 AS code) SELECT id, code, 'n' FROM src ON CONFLICT (code) DO UPDATE SET tag = excluded.tag RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_p_v SELECT id + 2, code + 20, tag FROM parts_p WHERE id IN (SELECT 2) ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_v SELECT id + 2, code + 20, tag FROM parts WHERE id IN (SELECT 2) ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO parts_v SELECT id + 2, code + 20, tag FROM parts WHERE id IN (SELECT 2) ON CONFLICT (code) DO NOTHING RETURNING id;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_p_v VALUES (2, 20, 'n') ON CONFLICT (code) DO UPDATE SET tag = (SELECT 'set') WHERE parts_p_v.id IN (SELECT 2) RETURNING (SELECT 'r'), tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO parts_v VALUES (2, 20, 'n') ON CONFLICT (code) DO UPDATE SET tag = (SELECT 'set') WHERE parts_v.id IN (SELECT 2) RETURNING (SELECT 'r'), tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO parts_v VALUES (2, 20, 'n') ON CONFLICT (code) DO UPDATE SET tag = (SELECT 'set') WHERE parts_v.id IN (SELECT 2) RETURNING (SELECT 'r'), tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_p_v SELECT id, code, (SELECT 'n') FROM src ON CONFLICT (code) DO UPDATE SET code = DEFAULT RETURNING id, code;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_v SELECT id, code, (SELECT 'n') FROM src ON CONFLICT (code) DO UPDATE SET code = DEFAULT RETURNING id, code;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH src AS (SELECT 3 AS id, 20 AS code) INSERT INTO parts_v SELECT id, code, (SELECT 'n') FROM src ON CONFLICT (code) DO UPDATE SET code = DEFAULT RETURNING id, code;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_p_owned VALUES (3, 30, (SELECT tag FROM parts_p_owned WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag \; RESET ROLE;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_owned VALUES (3, 30, (SELECT tag FROM parts_owned WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag \; RESET ROLE;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_owned VALUES (3, 30, (SELECT tag FROM parts_owned WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag \; RESET ROLE;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_p_owned VALUES (3, 30, (SELECT tag FROM parts_p WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_owned VALUES (3, 30, (SELECT tag FROM parts WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SET ROLE rb_view_adder;
INSERT INTO parts_owned VALUES (3, 30, (SELECT tag FROM parts WHERE id = 1)) ON CONFLICT (code) DO NOTHING RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH rowbranch_src AS (SELECT 2 AS id, 21 AS code) INSERT INTO parts_p_v SELECT id, code, 'n' FROM rowbranch_src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts_p;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH rowbranch_src AS (SELECT 2 AS id, 21 AS code) INSERT INTO parts_v SELECT id, code, 'n' FROM rowbranch_src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH rowbranch_src AS (SELECT 2 AS id, 21 AS code) INSERT INTO parts_v SELECT id, code, 'n' FROM rowbranch_src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;
SELECT string_agg(id || ':' || coalesce(code::text, '-') || ':' || tag, ' ' ORDER BY id) FROM parts;
ROLLBACK;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_view_upserts;
DROP OWNED BY rb_view_writer, rb_view_adder, rb_view_owner, rb_view_half;
DROP ROLE rb_view_writer, rb_view_adder, rb_view_owner, rb_view_half;
