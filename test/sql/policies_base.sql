\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE bob LOGIN;
CREATE ROLE carol LOGIN;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_main TO bob, carol;
ALTER TABLE items_on_main ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_main USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_main FOR SELECT TO carol USING (true);
INSERT INTO items_on_main VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items TO bob, carol;
ALTER TABLE items ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items FOR SELECT TO carol USING (true);
INSERT INTO items VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_f TO bob, carol;
ALTER TABLE items_on_f ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_f USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_f FOR SELECT TO carol USING (true);
SET session_replication_role = replica;
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_f AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_g TO bob, carol;
ALTER TABLE items_on_g ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_g USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_g FOR SELECT TO carol USING (true);
SET session_replication_role = replica;
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_g AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE VIEW items_inv_on_main WITH (security_invoker = true) AS SELECT id, owner, body FROM items_on_main;
CREATE VIEW items_inv_on_f WITH (security_invoker = true) AS SELECT id, owner, body FROM items_on_f;
CREATE VIEW items_inv_on_g WITH (security_invoker = true) AS SELECT id, owner, body FROM items_on_g;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW items_inv WITH (security_invoker = true) AS SELECT id, owner, body FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
GRANT SELECT, DELETE ON items_inv_on_main TO bob, carol;
GRANT SELECT, DELETE ON items_inv_on_f TO bob, carol;
GRANT SELECT, DELETE ON items_inv_on_g TO bob, carol;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
GRANT SELECT, DELETE ON items_inv TO bob, carol;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE VIEW items_all_on_main AS SELECT id FROM items_on_main;
CREATE VIEW items_all_on_f AS SELECT id FROM items_on_f;
CREATE VIEW items_all_on_g AS SELECT id FROM items_on_g;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE VIEW items_all AS SELECT id FROM items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
GRANT SELECT ON items_all_on_main TO bob, carol;
GRANT SELECT ON items_all_on_f TO bob, carol;
GRANT SELECT ON items_all_on_g TO bob, carol;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
GRANT SELECT ON items_all TO bob, carol;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET body = body || '-main' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '-main' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET owner = 'carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET owner = 'carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (10, 'mine') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (10, 'mine') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (11, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (11, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (3, 'bob', 'a key he cannot see');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (3, 'bob', 'a key he cannot see');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items_on_main SET body = 'c' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items SET body = 'c' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items_on_main WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (5, 'skipped') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (5, 'skipped') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (13, 'kept') ON CONFLICT (id) DO NOTHING RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (13, 'kept') ON CONFLICT (id) DO NOTHING RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (14, 'carol', 'not mine') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (14, 'carol', 'not mine') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (2, 'carol', 'not mine') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (2, 'carol', 'not mine') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (15, 'bob', 'ok'), (16, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (15, 'bob', 'ok'), (16, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items_on_main VALUES (17, 'carol', 'not mine') RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items VALUES (17, 'carol', 'not mine') RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items_on_main VALUES (18, 'carol', 'not mine') ON CONFLICT DO NOTHING RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items VALUES (18, 'carol', 'not mine') ON CONFLICT DO NOTHING RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (UPDATE items_on_main SET owner = 'carol' WHERE id = 2 RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (UPDATE items SET owner = 'carol' WHERE id = 2 RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET body = (SELECT string_agg(o.body, ',' ORDER BY o.id) FROM items_on_main o WHERE o.id IN (4, 5, 10)) WHERE id = 2 RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = (SELECT string_agg(o.body, ',' ORDER BY o.id) FROM items o WHERE o.id IN (4, 5, 10)) WHERE id = 2 RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
MERGE INTO items_on_main t USING (VALUES (2, '+'), (4, '+'), (5, '+')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
MERGE INTO items t USING (VALUES (2, '+'), (4, '+'), (5, '+')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
SELECT id FROM items_on_main WHERE pg_temp.seen(body) ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
SELECT id FROM items WHERE pg_temp.seen(body) ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
UPDATE items_on_main SET body = body WHERE pg_temp.seen(body) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
UPDATE items SET body = body WHERE pg_temp.seen(body) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
DELETE FROM items_on_main WHERE pg_temp.seen(body) AND id < 0 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
DELETE FROM items WHERE pg_temp.seen(body) AND id < 0 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_main;
SELECT id FROM peek ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
SELECT id FROM peek ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_main;
UPDATE peek SET body = body || '~' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
UPDATE peek SET body = body || '~' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_main;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_main;
INSERT INTO peek VALUES (19, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
INSERT INTO peek VALUES (19, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_inv_on_main WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_inv WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_all_on_main;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_all;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_main;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET body = body || '-f' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '-f' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET owner = 'carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET owner = 'carol' WHERE id = 1;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (10, 'mine') RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (10, 'mine') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (11, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (11, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (3, 'bob', 'a key he cannot see');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (3, 'bob', 'a key he cannot see');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items_on_f SET body = 'c' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
UPDATE items SET body = 'c' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items_on_f WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
DELETE FROM items WHERE id IN (1, 3) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (5, 'skipped') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (5, 'skipped') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (13, 'kept') ON CONFLICT (id) DO NOTHING RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (13, 'kept') ON CONFLICT (id) DO NOTHING RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (14, 'carol', 'not mine') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (14, 'carol', 'not mine') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (2, 'carol', 'not mine') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (2, 'carol', 'not mine') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (5, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (15, 'bob', 'ok'), (16, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (15, 'bob', 'ok'), (16, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items_on_f VALUES (17, 'carol', 'not mine') RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items VALUES (17, 'carol', 'not mine') RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items_on_f VALUES (18, 'carol', 'not mine') ON CONFLICT DO NOTHING RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
WITH w AS (INSERT INTO items VALUES (18, 'carol', 'not mine') ON CONFLICT DO NOTHING RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
WITH w AS (UPDATE items_on_f SET owner = 'carol' WHERE id = 2 RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
WITH w AS (UPDATE items SET owner = 'carol' WHERE id = 2 RETURNING id) SELECT id FROM w;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET body = (SELECT string_agg(o.body, ',' ORDER BY o.id) FROM items_on_f o WHERE o.id IN (4, 5, 10)) WHERE id = 2 RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = (SELECT string_agg(o.body, ',' ORDER BY o.id) FROM items o WHERE o.id IN (4, 5, 10)) WHERE id = 2 RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
MERGE INTO items_on_f t USING (VALUES (2, '+'), (4, '+'), (5, '+')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
MERGE INTO items t USING (VALUES (2, '+'), (4, '+'), (5, '+')) s(id, body) ON t.id = s.id WHEN MATCHED THEN UPDATE SET body = t.body || s.body RETURNING t.id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
SELECT id FROM items_on_f WHERE pg_temp.seen(body) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
SELECT id FROM items WHERE pg_temp.seen(body) ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
UPDATE items_on_f SET body = body WHERE pg_temp.seen(body) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
UPDATE items SET body = body WHERE pg_temp.seen(body) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
DELETE FROM items_on_f WHERE pg_temp.seen(body) AND id < 0 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE FUNCTION pg_temp.seen(text) RETURNS boolean LANGUAGE plpgsql COST 0.0001 AS $$ BEGIN IF $1 LIKE 'c%' OR $1 LIKE 'd%' THEN RAISE EXCEPTION 'a hidden row' USING ERRCODE = 'P0999'; END IF; RETURN true; END $$;
DELETE FROM items WHERE pg_temp.seen(body) AND id < 0 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_f;
SELECT id FROM peek ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
SELECT id FROM peek ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_f;
UPDATE peek SET body = body || '~' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
UPDATE peek SET body = body || '~' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_f;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_f;
INSERT INTO peek VALUES (19, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
INSERT INTO peek VALUES (19, 'carol', 'not mine');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_inv_on_f WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
DELETE FROM items_inv WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_all_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_all;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_on_g RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
DELETE FROM items RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_g (id, body) VALUES (12, 'hers') RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (12, 'hers') RETURNING owner;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DISABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_f DISABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_g DISABLE ROW LEVEL SECURITY;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DISABLE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ENABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_f ENABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_g ENABLE ROW LEVEL SECURITY;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ENABLE ROW LEVEL SECURITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY bob_reads ON items_on_main FOR SELECT TO bob USING (body LIKE 'c%');
CREATE POLICY bob_reads ON items_on_f FOR SELECT TO bob USING (body LIKE 'c%');
CREATE POLICY bob_reads ON items_on_g FOR SELECT TO bob USING (body LIKE 'c%');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY bob_reads ON items FOR SELECT TO bob USING (body LIKE 'c%');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY bob_reads ON items_on_main FOR SELECT TO bob USING (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY bob_reads ON items FOR SELECT TO bob USING (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP POLICY carol_reads ON items_on_main;
DROP POLICY carol_reads ON items_on_f;
DROP POLICY carol_reads ON items_on_g;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP POLICY carol_reads ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_k TO bob, carol;
ALTER TABLE items_on_k ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_k USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_k FOR SELECT TO carol USING (true);
CREATE VIEW items_inv_on_k WITH (security_invoker = true) AS SELECT id, owner, body FROM items_on_k;
GRANT SELECT, DELETE ON items_inv_on_k TO bob, carol;
CREATE VIEW items_all_on_k AS SELECT id FROM items_on_k;
GRANT SELECT ON items_all_on_k TO bob, carol;
ALTER TABLE items_on_k DISABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_k ENABLE ROW LEVEL SECURITY;
CREATE POLICY bob_reads ON items_on_k FOR SELECT TO bob USING (body LIKE 'c%');
DROP POLICY carol_reads ON items_on_k;
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_f;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (20, 'late main') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (20, 'late main') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_main;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (20, 'late f') RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (20, 'late f') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_f;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_k SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = 'x' WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_k (id, body) VALUES (20, 'late k') RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (20, 'late k') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION carol;
SELECT id FROM items_inv ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items_on_k;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
CREATE TEMP VIEW peek AS SELECT id, owner, body FROM items;
DELETE FROM peek WHERE owner <> 'bob' RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_m TO bob, carol;
ALTER TABLE items_on_m ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_m USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_m FOR SELECT TO carol USING (true);
CREATE VIEW items_inv_on_m WITH (security_invoker = true) AS SELECT id, owner, body FROM items_on_m;
GRANT SELECT, DELETE ON items_inv_on_m TO bob, carol;
CREATE VIEW items_all_on_m AS SELECT id FROM items_on_m;
GRANT SELECT ON items_all_on_m TO bob, carol;
ALTER TABLE items_on_m DISABLE ROW LEVEL SECURITY;
ALTER TABLE items_on_m ENABLE ROW LEVEL SECURITY;
CREATE POLICY bob_reads ON items_on_m FOR SELECT TO bob USING (body LIKE 'c%');
DROP POLICY carol_reads ON items_on_m;
SET session_replication_role = replica;
INSERT INTO items_on_m SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_m AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_m SET body = body || '-m' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '-m' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_m (id, body) VALUES (30, 'm') RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (30, 'm') RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items_on_m RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
DELETE FROM items RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_m WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_m;
DELETE FROM items_on_base_of_m;
INSERT INTO items_on_m SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_m SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP VIEW items_inv_on_main, items_inv_on_f, items_inv_on_g, items_inv, items_all_on_main, items_all_on_f, items_all_on_g, items_all, items_inv_on_k, items_all_on_k, items_inv_on_m, items_all_on_m;
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_g, items_on_base_of_g, items_on_k, items_on_base_of_k, items_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob, carol;
DROP ROLE bob, carol;
