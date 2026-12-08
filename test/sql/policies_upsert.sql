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
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (2, 'again') ON CONFLICT (id) DO UPDATE SET body = items_on_main.body || '+' || EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'again') ON CONFLICT (id) DO UPDATE SET body = items.body || '+' || EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_main SET body = body || '!' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '!' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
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
INSERT INTO items_on_main (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (10, 'new') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (10, 'new') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (11, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'never';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (11, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'never';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main VALUES (2, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'kept';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (2, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'kept';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (2, 'same') ON CONFLICT (id) DO UPDATE SET body = 'changed' WHERE items_on_main.body = 'no such' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'same') ON CONFLICT (id) DO UPDATE SET body = 'changed' WHERE items.body = 'no such' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_main (id, body) VALUES (12, 'a'), (5, 'b') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (12, 'a'), (5, 'b') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_main (id, body) VALUES (1, 'hers') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (1, 'hers') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_main (id, body) VALUES (4, 'm4'), (13, 'm13') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (4, 'm4'), (13, 'm13') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
INSERT INTO items_on_f (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (2, 'again') ON CONFLICT (id) DO UPDATE SET body = items_on_f.body || '+' || EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'again') ON CONFLICT (id) DO UPDATE SET body = items.body || '+' || EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE items_on_f SET body = body || '!' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE items SET body = body || '!' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (1, 'up') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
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
INSERT INTO items_on_f (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (3, 'up') ON CONFLICT (id) DO UPDATE SET body = 'taken' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (10, 'new') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (10, 'new') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (11, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'never';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (11, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'never';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f VALUES (2, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'kept';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items VALUES (2, 'carol', 'not his') ON CONFLICT (id) DO UPDATE SET body = 'kept';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'carol';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'x') ON CONFLICT (id) DO UPDATE SET owner = 'carol';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (2, 'same') ON CONFLICT (id) DO UPDATE SET body = 'changed' WHERE items_on_f.body = 'no such' RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'same') ON CONFLICT (id) DO UPDATE SET body = 'changed' WHERE items.body = 'no such' RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_f (id, body) VALUES (12, 'a'), (5, 'b') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (12, 'a'), (5, 'b') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_f (id, body) VALUES (1, 'hers') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (1, 'hers') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_f (id, body) VALUES (4, 'm4'), (13, 'm13') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (4, 'm4'), (13, 'm13') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, owner text NOT NULL DEFAULT current_user, body text NOT NULL);
GRANT SELECT, INSERT, UPDATE, DELETE ON items_on_k TO bob, carol;
ALTER TABLE items_on_k ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON items_on_k USING (owner = current_user) WITH CHECK (owner = current_user);
CREATE POLICY carol_reads ON items_on_k FOR SELECT TO carol USING (true);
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
INSERT INTO items_on_k (id, body) VALUES (2, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (2, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_k (id, body) VALUES (5, 'later') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (5, 'later') ON CONFLICT (id) DO UPDATE SET body = 'taken';
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_k (id, body) VALUES (14, 'later') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (14, 'later') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner, body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_k (id, body) VALUES (13, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (13, 'later') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, owner, body;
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
INSERT INTO items_on_m (id, body) VALUES (1, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (1, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO items_on_m (id, body) VALUES (15, 'merged') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION bob;
INSERT INTO items (id, body) VALUES (15, 'merged') ON CONFLICT (id) DO UPDATE SET body = 'never' RETURNING owner;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_m (id, body) VALUES (3, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (3, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING body;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION carol;
INSERT INTO items_on_m (id, body) VALUES (5, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SET SESSION AUTHORIZATION carol;
INSERT INTO items (id, body) VALUES (5, 'merged') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body;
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
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_k, items_on_base_of_k, items_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY bob, carol;
DROP ROLE bob, carol;
