\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;
CREATE FUNCTION stamp() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.body := NEW.body || TG_ARGV[0]; RETURN NEW; END $$;
CREATE FUNCTION log_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), coalesce(NEW.body, OLD.body); RETURN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE items_log (op text, id int, body text);
INSERT INTO items (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;
CREATE TRIGGER early AFTER INSERT ON items FOR EACH ROW EXECUTE FUNCTION log_row('items_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE items_on_main_log (op text, id int, body text);
INSERT INTO items_on_main (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;
CREATE TRIGGER early AFTER INSERT ON items_on_main FOR EACH ROW EXECUTE FUNCTION log_row('items_on_main_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_base_of_f (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_base_of_f SELECT * FROM items_on_main;
CREATE TABLE items_on_f_log (LIKE items_on_main_log);
CREATE TRIGGER early AFTER INSERT ON items_on_f FOR EACH ROW EXECUTE FUNCTION log_row('items_on_f_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_base_of_g (LIKE items_on_main INCLUDING ALL);
INSERT INTO items_base_of_g SELECT * FROM items_on_main;
CREATE TABLE items_on_g_log (LIKE items_on_main_log);
CREATE TRIGGER early AFTER INSERT ON items_on_g FOR EACH ROW EXECUTE FUNCTION log_row('items_on_g_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER bump BEFORE UPDATE ON items_on_main FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER bump BEFORE UPDATE ON items_on_f FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER bump BEFORE UPDATE ON items_on_g FOR EACH ROW EXECUTE FUNCTION bump();
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER bump BEFORE UPDATE ON items FOR EACH ROW EXECUTE FUNCTION bump();
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON items_on_main FOR EACH ROW EXECUTE FUNCTION log_row('items_on_main_log');
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON items_on_f FOR EACH ROW EXECUTE FUNCTION log_row('items_on_f_log');
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON items_on_g FOR EACH ROW EXECUTE FUNCTION log_row('items_on_g_log');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON items FOR EACH ROW EXECUTE FUNCTION log_row('items_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER bump BEFORE UPDATE ON items_on_main FOR EACH ROW EXECUTE FUNCTION bump();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER bump BEFORE UPDATE ON items FOR EACH ROW EXECUTE FUNCTION bump();
\o
\c
SET client_min_messages = warning;
UPDATE items_on_main SET body = body || '-main' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items SET body = body || '-main' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, body) VALUES (10, 'new on main') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items (id, body) VALUES (10, 'new on main') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = body || '-f' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = body || '-f' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, body) VALUES (10, 'new on f') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, body) VALUES (10, 'new on f') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET body = body || '-g' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET body = body || '-g' WHERE id = 1 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, body) VALUES (10, 'new on g') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, body) VALUES (10, 'new on g') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = body || '+' WHERE id IN (1, 2, 10) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = body || '+' WHERE id IN (1, 2, 10) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM items_on_g WHERE id IN (3, 10) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM items WHERE id IN (3, 10) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM items_on_main_log UNION ALL SELECT op, id, body FROM items_on_f_log UNION ALL SELECT op, id, body FROM items_on_g_log) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (LIKE items_on_f INCLUDING ALL);
INSERT INTO items_on_k SELECT * FROM items_on_f;
CREATE TABLE items_base_of_k (LIKE items_on_f INCLUDING ALL);
INSERT INTO items_base_of_k SELECT * FROM items_on_f;
CREATE TABLE items_on_k_log (LIKE items_on_f_log);
CREATE TRIGGER early AFTER INSERT ON items_on_k FOR EACH ROW EXECUTE FUNCTION log_row('items_on_k_log');
CREATE TRIGGER bump BEFORE UPDATE ON items_on_k FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON items_on_k FOR EACH ROW EXECUTE FUNCTION log_row('items_on_k_log');
\o
\c
SET client_min_messages = warning;
UPDATE items_on_k SET body = 'k2' WHERE id = 2 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET body = 'k2' WHERE id = 2 RETURNING rev;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM items_on_main_log UNION ALL SELECT op, id, body FROM items_on_f_log UNION ALL SELECT op, id, body FROM items_on_g_log UNION ALL SELECT op, id, body FROM items_on_k_log) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON items_on_main FOR EACH ROW EXECUTE FUNCTION stamp('!');
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON items_on_f FOR EACH ROW EXECUTE FUNCTION stamp('!');
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON items_on_g FOR EACH ROW EXECUTE FUNCTION stamp('!');
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON items_on_k FOR EACH ROW EXECUTE FUNCTION stamp('!');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER stamp BEFORE INSERT OR UPDATE ON items FOR EACH ROW EXECUTE FUNCTION stamp('!');
\o
\c
SET client_min_messages = warning;
UPDATE items_on_g SET body = 'g4' WHERE id = 4 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET body = 'g4' WHERE id = 4 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, body) VALUES (11, 'm11') RETURNING body;
\c
SET client_min_messages = warning;
INSERT INTO items (id, body) VALUES (11, 'm11') RETURNING body;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DISABLE TRIGGER bump;
ALTER TABLE items_on_f DISABLE TRIGGER bump;
ALTER TABLE items_on_g DISABLE TRIGGER bump;
ALTER TABLE items_on_k DISABLE TRIGGER bump;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DISABLE TRIGGER bump;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = 'quiet' WHERE id = 5 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = 'quiet' WHERE id = 5 RETURNING body, rev;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ENABLE TRIGGER bump;
ALTER TABLE items_on_f ENABLE TRIGGER bump;
ALTER TABLE items_on_g ENABLE TRIGGER bump;
ALTER TABLE items_on_k ENABLE TRIGGER bump;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ENABLE TRIGGER bump;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = 'loud' WHERE id = 5 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = 'loud' WHERE id = 5 RETURNING body, rev;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER stamp ON items_on_main;
DROP TRIGGER stamp ON items_on_f;
DROP TRIGGER stamp ON items_on_g;
DROP TRIGGER stamp ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER stamp ON items;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_k SET body = 'plain' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET body = 'plain' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER early ON items_on_main;
DROP TRIGGER early ON items_on_f;
DROP TRIGGER early ON items_on_g;
DROP TRIGGER early ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER early ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER logged ON items_on_main;
DROP TRIGGER logged ON items_on_f;
DROP TRIGGER logged ON items_on_g;
DROP TRIGGER logged ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER logged ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER logged ON items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER logged ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER IF EXISTS logged ON items_on_main;
DROP TRIGGER IF EXISTS logged ON items_on_f;
DROP TRIGGER IF EXISTS logged ON items_on_g;
DROP TRIGGER IF EXISTS logged ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER IF EXISTS logged ON items;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET body = 'still bumped' WHERE id = 12 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items SET body = 'still bumped' WHERE id = 12 RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET body = 'still bumped' WHERE id = 12 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET body = 'still bumped' WHERE id = 12 RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_k (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items (id, body) VALUES (12, 'unlogged') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET body = 'still bumped' WHERE id = 12 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET body = 'still bumped' WHERE id = 12 RETURNING rev;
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
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM items_on_main_log UNION ALL SELECT op, id, body FROM items_on_f_log UNION ALL SELECT op, id, body FROM items_on_g_log UNION ALL SELECT op, id, body FROM items_on_k_log) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
DROP TABLE items_log, items_on_main, items_on_main_log, items, items_on_f, items_base_of_f, items_on_f_log, items_on_g, items_base_of_g, items_on_g_log, items_on_k, items_base_of_k, items_on_k_log;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION bump(), stamp(), log_row();
