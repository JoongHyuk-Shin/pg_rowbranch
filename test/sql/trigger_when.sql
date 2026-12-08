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
CREATE TABLE items_on_main (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log_on_main (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items_on_main FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items_on_main FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_main');
CREATE TRIGGER log_big AFTER INSERT ON items_on_main FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log_on_main');
CREATE TRIGGER log_gone AFTER DELETE ON items_on_main FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log_on_main');
INSERT INTO items_on_main (id, body) SELECT k, 'b' || k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items FOR EACH ROW EXECUTE FUNCTION log_row('items_log');
CREATE TRIGGER log_big AFTER INSERT ON items FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log');
CREATE TRIGGER log_gone AFTER DELETE ON items FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log');
INSERT INTO items (id, body) SELECT k, 'b' || k FROM generate_series(1, 8) k;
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
CREATE TABLE items_on_f (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log_on_f (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items_on_f FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items_on_f FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_f');
CREATE TRIGGER log_big AFTER INSERT ON items_on_f FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log_on_f');
CREATE TRIGGER log_gone AFTER DELETE ON items_on_f FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log_on_f');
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
CREATE TABLE items_on_g (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log_on_g (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items_on_g FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items_on_g FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_g');
CREATE TRIGGER log_big AFTER INSERT ON items_on_g FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log_on_g');
CREATE TRIGGER log_gone AFTER DELETE ON items_on_g FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log_on_g');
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
UPDATE items_on_main SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET body = body || '-main' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items SET body = body || '-main' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, body) VALUES (50, 'small main'), (150, 'big main') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO items (id, body) VALUES (50, 'small main'), (150, 'big main') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = body || '-f' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = body || '-f' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, body) VALUES (50, 'small f'), (150, 'big f') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, body) VALUES (50, 'small f'), (150, 'big f') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE items_on_g SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET body = body WHERE id = 1 RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET body = body || '-g' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET body = body || '-g' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_g SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE items SET note = 'n' WHERE id = 3 RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, body) VALUES (50, 'small g'), (150, 'big g') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, body) VALUES (50, 'small g'), (150, 'big g') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = CASE WHEN id % 2 = 0 THEN body || '+' ELSE body END, note = 'both' WHERE id <= 6 RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = CASE WHEN id % 2 = 0 THEN body || '+' ELSE body END, note = 'both' WHERE id <= 6 RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM items_on_f WHERE id IN (1, 2, 4) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM items WHERE id IN (1, 2, 4) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM items_on_g WHERE id IN (2, 5, 150) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM items WHERE id IN (2, 5, 150) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO items_on_g (id, body) VALUES (2, 'again') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO items (id, body) VALUES (2, 'again') RETURNING rev;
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
SELECT * FROM (SELECT op, id, body FROM items_log_on_main UNION ALL SELECT op, id, body FROM items_log_on_f UNION ALL SELECT op, id, body FROM items_log_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items_on_main FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items_on_f FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items_on_g FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items_on_main FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_main');
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items_on_f FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_f');
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items_on_g FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items FOR EACH ROW EXECUTE FUNCTION log_row('items_log');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER late_when BEFORE UPDATE ON items_on_main FOR EACH ROW WHEN (NEW.note = 'x') EXECUTE FUNCTION stamp('?');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER late_when BEFORE UPDATE ON items FOR EACH ROW WHEN (NEW.note = 'x') EXECUTE FUNCTION stamp('?');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log_on_k (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items_on_k FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items_on_k FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_k');
CREATE TRIGGER log_big AFTER INSERT ON items_on_k FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log_on_k');
CREATE TRIGGER log_gone AFTER DELETE ON items_on_k FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log_on_k');
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items_on_k FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items_on_k FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_k');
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
UPDATE items_on_main SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_main SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
UPDATE items SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main (id, body, note) VALUES (200, 'late main', 'stamp') RETURNING body;
\c
SET client_min_messages = warning;
INSERT INTO items (id, body, note) VALUES (200, 'late main', 'stamp') RETURNING body;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_f SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f (id, body, note) VALUES (200, 'late f', 'stamp') RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, body, note) VALUES (200, 'late f', 'stamp') RETURNING body;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET note = 'stamp' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET body = body || '.' WHERE id = 6 RETURNING body, rev;
\c
SET client_min_messages = warning;
UPDATE items_on_k SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE items SET note = NULL WHERE id = 7 RETURNING body;
\c
SET client_min_messages = warning;
INSERT INTO items_on_k (id, body, note) VALUES (200, 'late k', 'stamp') RETURNING body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items (id, body, note) VALUES (200, 'late k', 'stamp') RETURNING body;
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
SELECT * FROM (SELECT op, id, body FROM items_log_on_main UNION ALL SELECT op, id, body FROM items_log_on_f UNION ALL SELECT op, id, body FROM items_log_on_g UNION ALL SELECT op, id, body FROM items_log_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER log_body ON items_on_main;
DROP TRIGGER log_body ON items_on_f;
DROP TRIGGER log_body ON items_on_g;
DROP TRIGGER log_body ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER log_body ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER late_when ON items_on_main;
DROP TRIGGER late_when ON items_on_f;
DROP TRIGGER late_when ON items_on_g;
DROP TRIGGER late_when ON items_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER late_when ON items;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DISABLE TRIGGER bump_changed;
ALTER TABLE items_on_f DISABLE TRIGGER bump_changed;
ALTER TABLE items_on_g DISABLE TRIGGER bump_changed;
ALTER TABLE items_on_k DISABLE TRIGGER bump_changed;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DISABLE TRIGGER bump_changed;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = 'quiet', note = 'stamp' WHERE id = 8 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = 'quiet', note = 'stamp' WHERE id = 8 RETURNING body, rev;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ENABLE TRIGGER bump_changed;
ALTER TABLE items_on_f ENABLE TRIGGER bump_changed;
ALTER TABLE items_on_g ENABLE TRIGGER bump_changed;
ALTER TABLE items_on_k ENABLE TRIGGER bump_changed;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ENABLE TRIGGER bump_changed;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_f SET body = 'loud' WHERE id = 8 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE items SET body = 'loud' WHERE id = 8 RETURNING body, rev;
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
SELECT * FROM (SELECT op, id, body FROM items_log_on_main UNION ALL SELECT op, id, body FROM items_log_on_f UNION ALL SELECT op, id, body FROM items_log_on_g UNION ALL SELECT op, id, body FROM items_log_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0, note text);
CREATE TABLE items_log_on_m (op text, id int, body text);
CREATE TRIGGER bump_changed BEFORE UPDATE ON items_on_m FOR EACH ROW WHEN (OLD.body IS DISTINCT FROM NEW.body) EXECUTE FUNCTION bump();
CREATE TRIGGER log_body AFTER UPDATE OF body ON items_on_m FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_m');
CREATE TRIGGER log_big AFTER INSERT ON items_on_m FOR EACH ROW WHEN (NEW.id >= 100) EXECUTE FUNCTION log_row('items_log_on_m');
CREATE TRIGGER log_gone AFTER DELETE ON items_on_m FOR EACH ROW WHEN (OLD.rev > 0) EXECUTE FUNCTION log_row('items_log_on_m');
CREATE TRIGGER late_when BEFORE INSERT OR UPDATE ON items_on_m FOR EACH ROW WHEN (NEW.note = 'stamp') EXECUTE FUNCTION stamp('!');
CREATE TRIGGER late_of AFTER UPDATE OF note, rev ON items_on_m FOR EACH ROW EXECUTE FUNCTION log_row('items_log_on_m');
DROP TRIGGER log_body ON items_on_m;
DROP TRIGGER late_when ON items_on_m;
ALTER TABLE items_on_m DISABLE TRIGGER bump_changed;
ALTER TABLE items_on_m ENABLE TRIGGER bump_changed;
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
UPDATE items_on_m SET body = body || '-m', note = 'm' WHERE id IN (5, 7) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE items SET body = body || '-m', note = 'm' WHERE id IN (5, 7) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM items_on_m WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM items WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_m (id, body) VALUES (300, 'big m') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items (id, body) VALUES (300, 'big m') RETURNING id;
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
SELECT * FROM (SELECT op, id, body FROM items_log_on_main UNION ALL SELECT op, id, body FROM items_log_on_f UNION ALL SELECT op, id, body FROM items_log_on_g UNION ALL SELECT op, id, body FROM items_log_on_k UNION ALL SELECT op, id, body FROM items_log_on_m) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM items_log ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, items_log_on_main, items_log, items, items_on_f, items_log_on_f, items_on_base_of_f, items_on_g, items_log_on_g, items_on_base_of_g, items_on_k, items_log_on_k, items_on_base_of_k, items_on_m, items_log_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION bump(), stamp(), log_row();
