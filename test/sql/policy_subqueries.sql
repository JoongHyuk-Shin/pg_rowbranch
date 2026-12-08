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
CREATE TABLE shares_on_main (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);
CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);
CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);
INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;
INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_main, shares_on_main TO bob, carol;
GRANT SELECT ON staff TO bob, carol;
ALTER TABLE items_on_main ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_main USING (owner = current_user) WITH CHECK (owner = current_user);
INSERT INTO items_on_main VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5'), (6, 'dave', 'd6');
INSERT INTO shares_on_main VALUES (1, 3, 'bob'), (2, 5, 'bob'), (3, 1, 'carol'), (4, 5, 'carol'), (5, 40, 'bob');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
CREATE TABLE shares (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);
CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);
CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);
INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;
INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;
GRANT SELECT, INSERT, UPDATE, DELETE ON items, shares TO bob, carol;
GRANT SELECT ON staff TO bob, carol;
ALTER TABLE items ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items USING (owner = current_user) WITH CHECK (owner = current_user);
INSERT INTO items VALUES (1, 'bob', 'b1'), (2, 'bob', 'b2'), (3, 'carol', 'c3'), (4, 'carol', 'c4'), (5, 'dave', 'd5'), (6, 'dave', 'd6');
INSERT INTO shares VALUES (1, 3, 'bob'), (2, 5, 'bob'), (3, 1, 'carol'), (4, 5, 'carol'), (5, 40, 'bob');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
SELECT rowbranch.enable('shares');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
CREATE TABLE shares_on_f (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);
CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);
CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);
INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;
INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_f, shares_on_f TO bob, carol;
GRANT SELECT ON staff TO bob, carol;
ALTER TABLE items_on_f ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_f USING (owner = current_user) WITH CHECK (owner = current_user);
SET session_replication_role = replica;
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_f AS SELECT * FROM items_on_main;
INSERT INTO shares_on_f SELECT * FROM shares_on_main;
CREATE TABLE shares_on_base_of_f AS SELECT * FROM shares_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY shared_rows ON items_on_main FOR SELECT USING (EXISTS (SELECT 1 FROM shares_on_main s WHERE s.item_id = items_on_main.id AND s.reader = current_user));
CREATE POLICY shared_rows ON items_on_f FOR SELECT USING (EXISTS (SELECT 1 FROM shares_on_f s WHERE s.item_id = items_on_f.id AND s.reader = current_user));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY shared_rows ON items FOR SELECT USING (EXISTS (SELECT 1 FROM shares s WHERE s.item_id = items.id AND s.reader = current_user));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY lead_edits ON items_on_main FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);
CREATE POLICY lead_edits ON items_on_f FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY lead_edits ON items FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY shared_inserts ON items_on_main FOR INSERT WITH CHECK (id IN (SELECT item_id FROM shares_on_main WHERE reader = current_user));
CREATE POLICY shared_inserts ON items_on_f FOR INSERT WITH CHECK (id IN (SELECT item_id FROM shares_on_f WHERE reader = current_user));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY shared_inserts ON items FOR INSERT WITH CHECK (id IN (SELECT item_id FROM shares WHERE reader = current_user));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY keep_shared ON items_on_main AS RESTRICTIVE FOR DELETE USING (NOT EXISTS (SELECT 1 FROM shares_on_main s WHERE s.item_id = items_on_main.id));
CREATE POLICY keep_shared ON items_on_f AS RESTRICTIVE FOR DELETE USING (NOT EXISTS (SELECT 1 FROM shares_on_f s WHERE s.item_id = items_on_f.id));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY keep_shared ON items AS RESTRICTIVE FOR DELETE USING (NOT EXISTS (SELECT 1 FROM shares s WHERE s.item_id = items.id));
\o
\c
SET client_min_messages = warning;
INSERT INTO shares_on_f VALUES (10, 4, 'bob'); DELETE FROM shares_on_f WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shares VALUES (10, 4, 'bob'); DELETE FROM shares WHERE id = 2;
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
SELECT id, body FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_main WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items_on_main i JOIN shares_on_main s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items i JOIN shares s ON s.item_id = i.id ORDER BY 1, 2;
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
SELECT id, body FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_f WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items_on_f i JOIN shares_on_f s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items i JOIN shares s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET body = body || '-b' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '-b' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items_on_main SET body = body || '-c' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items SET body = body || '-c' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (30, 'bob', 'own');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (30, 'bob', 'own');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (40, 'dave', 'shared before it existed');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (40, 'dave', 'shared before it existed');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (41, 'dave', 'not shared');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (41, 'dave', 'not shared');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_main VALUES (40, 'carol', 'taken');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items VALUES (40, 'carol', 'taken');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_on_main RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items_on_main WHERE id IN (3, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items WHERE id IN (3, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, owner, body FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, owner, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, owner, body FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, owner, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET body = body || '-b' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '-b' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items_on_f SET body = body || '-c' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
UPDATE items SET body = body || '-c' RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (30, 'bob', 'own');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (30, 'bob', 'own');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (40, 'dave', 'shared before it existed');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (40, 'dave', 'shared before it existed');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (41, 'dave', 'not shared');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (41, 'dave', 'not shared');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_f VALUES (40, 'carol', 'taken');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
INSERT INTO items VALUES (40, 'carol', 'taken');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM items_on_f RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
DELETE FROM items RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
DELETE FROM items_on_f WHERE id IN (3, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
DELETE FROM items WHERE id IN (3, 4) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, owner, body FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
SELECT id, owner, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, owner, body FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
SELECT id, owner, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shares_on_f b FULL JOIN shares_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shares'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
CREATE TABLE shares_on_k (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);
CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);
CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);
INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;
INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_k, shares_on_k TO bob, carol;
GRANT SELECT ON staff TO bob, carol;
ALTER TABLE items_on_k ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_k USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY shared_rows ON items_on_k FOR SELECT USING (EXISTS (SELECT 1 FROM shares_on_k s WHERE s.item_id = items_on_k.id AND s.reader = current_user));
CREATE POLICY lead_edits ON items_on_k FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);
CREATE POLICY shared_inserts ON items_on_k FOR INSERT WITH CHECK (id IN (SELECT item_id FROM shares_on_k WHERE reader = current_user));
CREATE POLICY keep_shared ON items_on_k AS RESTRICTIVE FOR DELETE USING (NOT EXISTS (SELECT 1 FROM shares_on_k s WHERE s.item_id = items_on_k.id));
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_f;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_f;
INSERT INTO shares_on_k SELECT * FROM shares_on_f;
CREATE TABLE shares_on_base_of_k AS SELECT * FROM shares_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
DELETE FROM shares_on_k WHERE reader = 'carol';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM shares WHERE reader = 'carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_k WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items_on_k i JOIN shares_on_k s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items i JOIN shares s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE POLICY vault_rows ON items_on_main FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));
CREATE POLICY vault_rows ON items_on_f FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));
CREATE POLICY vault_rows ON items_on_k FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE POLICY vault_rows ON items FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));
\o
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
SELECT id FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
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
SELECT id FROM items_on_k ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
SELECT id FROM items ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP POLICY vault_rows ON items_on_main;
DROP POLICY vault_rows ON items_on_f;
DROP POLICY vault_rows ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP POLICY vault_rows ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
CREATE TABLE shares_on_m (id int PRIMARY KEY, item_id int NOT NULL, reader text NOT NULL);
CREATE TABLE IF NOT EXISTS staff (name text PRIMARY KEY, lead boolean NOT NULL);
CREATE TABLE IF NOT EXISTS vault (id int PRIMARY KEY);
INSERT INTO staff VALUES ('bob', false), ('carol', true) ON CONFLICT DO NOTHING;
INSERT INTO vault VALUES (1), (2), (3) ON CONFLICT DO NOTHING;
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_m, shares_on_m TO bob, carol;
GRANT SELECT ON staff TO bob, carol;
ALTER TABLE items_on_m ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_m USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY shared_rows ON items_on_m FOR SELECT USING (EXISTS (SELECT 1 FROM shares_on_m s WHERE s.item_id = items_on_m.id AND s.reader = current_user));
CREATE POLICY lead_edits ON items_on_m FOR UPDATE USING ((SELECT lead FROM staff WHERE name = current_user)) WITH CHECK (true);
CREATE POLICY shared_inserts ON items_on_m FOR INSERT WITH CHECK (id IN (SELECT item_id FROM shares_on_m WHERE reader = current_user));
CREATE POLICY keep_shared ON items_on_m AS RESTRICTIVE FOR DELETE USING (NOT EXISTS (SELECT 1 FROM shares_on_m s WHERE s.item_id = items_on_m.id));
CREATE POLICY vault_rows ON items_on_m FOR SELECT TO carol USING (id IN (SELECT v.id FROM vault v));
DROP POLICY vault_rows ON items_on_m;
SET session_replication_role = replica;
INSERT INTO items_on_m SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_m AS SELECT * FROM items_on_main;
INSERT INTO shares_on_m SELECT * FROM shares_on_main;
CREATE TABLE shares_on_base_of_m AS SELECT * FROM shares_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO shares_on_m VALUES (20, 6, 'bob');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO shares VALUES (20, 6, 'bob');
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items_on_m ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items_on_m ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_m WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items_on_m i JOIN shares_on_m s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items i JOIN shares s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_m SET body = 'm' WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = 'm' WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
UPDATE items_on_m SET body = 'lead on m' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
UPDATE items SET body = 'lead on m' WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shares_on_m b FULL JOIN shares_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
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
CREATE TEMP TABLE moved_shares AS SELECT coalesce(b.id, o.id) AS id FROM shares_on_m b FULL JOIN shares_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM shares_on_main WHERE id IN (SELECT id FROM moved_shares);
INSERT INTO shares_on_main SELECT * FROM shares_on_m WHERE id IN (SELECT id FROM moved_shares);
DELETE FROM shares_on_m;
DELETE FROM shares_on_base_of_m;
INSERT INTO shares_on_m SELECT * FROM shares_on_main;
INSERT INTO shares_on_base_of_m SELECT * FROM shares_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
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
SELECT id, body FROM items_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT id, body FROM items ORDER BY id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items_on_main WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
SELECT count(*) FROM items WHERE body LIKE 'd%';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items_on_main i JOIN shares_on_main s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
SELECT i.id, s.reader FROM items i JOIN shares s ON s.item_id = i.id ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shares_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM shares r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shares_on_f b FULL JOIN shares_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'shares'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shares_on_k b FULL JOIN shares_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'shares'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM shares_on_m b FULL JOIN shares_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'shares'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, shares_on_main, staff, vault, items, shares, items_on_f, shares_on_f, items_on_base_of_f, shares_on_base_of_f, items_on_k, shares_on_k, items_on_base_of_k, shares_on_base_of_k, items_on_m, shares_on_m, items_on_base_of_m, shares_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob, carol;
DROP ROLE bob, carol;
