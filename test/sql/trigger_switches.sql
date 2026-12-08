\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION bump() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.rev := OLD.rev + 1; RETURN NEW; END $$;
CREATE FUNCTION log_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, coalesce(NEW.id, OLD.id), coalesce(NEW.body, OLD.body); RETURN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_main (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_main (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs_on_main FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_main');
INSERT INTO docs_on_main (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE docs (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs FOR EACH ROW EXECUTE FUNCTION log_row('audit');
INSERT INTO docs (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('docs');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_f (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_f (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs_on_f FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_f');
SET session_replication_role = replica;
INSERT INTO docs_on_f SELECT * FROM docs_on_main;
CREATE TABLE docs_on_base_of_f AS SELECT * FROM docs_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_g (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_g (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs_on_g FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_g');
SET session_replication_role = replica;
INSERT INTO docs_on_g SELECT * FROM docs_on_main;
CREATE TABLE docs_on_base_of_g AS SELECT * FROM docs_on_main;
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
CREATE TRIGGER bump BEFORE UPDATE ON docs_on_main FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER bump BEFORE UPDATE ON docs_on_f FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER bump BEFORE UPDATE ON docs_on_g FOR EACH ROW EXECUTE FUNCTION bump();
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER bump BEFORE UPDATE ON docs FOR EACH ROW EXECUTE FUNCTION bump();
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs_on_main FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_main');
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs_on_f FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_f');
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs_on_g FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs FOR EACH ROW EXECUTE FUNCTION log_row('audit');
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (10, 'new 10') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (10, 'new 10') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 10) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 10) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 10 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (11, 'new 11') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (11, 'new 11') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 11) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 11) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 11 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (12, 'new 12') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (12, 'new 12') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 12) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 12) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main DISABLE TRIGGER USER;
ALTER TABLE docs_on_f DISABLE TRIGGER USER;
ALTER TABLE docs_on_g DISABLE TRIGGER USER;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER USER;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (20, 'new 20') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (20, 'new 20') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 20) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 20) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 20 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (21, 'new 21') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (21, 'new 21') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 21) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 21) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 21 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (22, 'new 22') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (22, 'new 22') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 22) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 22) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 22 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 22 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE TRIGGER logged;
ALTER TABLE docs_on_f ENABLE TRIGGER logged;
ALTER TABLE docs_on_g ENABLE TRIGGER logged;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE TRIGGER logged;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (30, 'new 30') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (30, 'new 30') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 30) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 30) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 30 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (31, 'new 31') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (31, 'new 31') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 31) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 31) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 31 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (32, 'new 32') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (32, 'new 32') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 32) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 32) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 32 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 32 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE TRIGGER USER;
ALTER TABLE docs_on_f ENABLE TRIGGER USER;
ALTER TABLE docs_on_g ENABLE TRIGGER USER;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE TRIGGER USER;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (40, 'new 40') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (40, 'new 40') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 40) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 40) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 40 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 40 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (41, 'new 41') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (41, 'new 41') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 41) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 41) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 41 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (42, 'new 42') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (42, 'new 42') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 42) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 42) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 42 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 42 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main DISABLE TRIGGER ALL;
ALTER TABLE docs_on_f DISABLE TRIGGER ALL;
ALTER TABLE docs_on_g DISABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (50, 'new 50') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (50, 'new 50') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 50) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 50) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 50 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (51, 'new 51') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (51, 'new 51') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 51) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 51) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 51 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 51 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (52, 'new 52') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (52, 'new 52') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 52) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 52) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 52 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 52 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_k (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_k (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs_on_k FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_k');
CREATE TRIGGER bump BEFORE UPDATE ON docs_on_k FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs_on_k FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_k');
ALTER TABLE docs_on_k DISABLE TRIGGER USER;
ALTER TABLE docs_on_k ENABLE TRIGGER logged;
ALTER TABLE docs_on_k ENABLE TRIGGER USER;
ALTER TABLE docs_on_k DISABLE TRIGGER ALL;
SET session_replication_role = replica;
INSERT INTO docs_on_k SELECT * FROM docs_on_f;
CREATE TABLE docs_on_base_of_k AS SELECT * FROM docs_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
UPDATE docs_on_k SET body = 'k quiet' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE docs SET body = 'k quiet' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE TRIGGER ALL;
ALTER TABLE docs_on_f ENABLE TRIGGER ALL;
ALTER TABLE docs_on_g ENABLE TRIGGER ALL;
ALTER TABLE docs_on_k ENABLE TRIGGER ALL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE TRIGGER ALL;
\o
\c
SET client_min_messages = warning;
UPDATE docs_on_k SET body = 'k loud' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE docs SET body = 'k loud' WHERE id = 2 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (60, 'new 60') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (60, 'new 60') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 60) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 60) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 60 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 60 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (61, 'new 61') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (61, 'new 61') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 61) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 61) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 61 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 61 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (62, 'new 62') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (62, 'new 62') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 62) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 62) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 62 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 62 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_k b FULL JOIN docs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g UNION ALL SELECT op, id, body FROM audit_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TRIGGER logged ON docs_on_main RENAME TO audited;
ALTER TRIGGER logged ON docs_on_f RENAME TO audited;
ALTER TRIGGER logged ON docs_on_g RENAME TO audited;
ALTER TRIGGER logged ON docs_on_k RENAME TO audited;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TRIGGER logged ON docs RENAME TO audited;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TRIGGER logged ON docs_on_main RENAME TO again;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TRIGGER logged ON docs RENAME TO again;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TRIGGER audited ON docs_on_main RENAME TO bump;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TRIGGER audited ON docs RENAME TO bump;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (70, 'new 70') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (70, 'new 70') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 70) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 70) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 70 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 70 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (71, 'new 71') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (71, 'new 71') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 71) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 71) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 71 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 71 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (72, 'new 72') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (72, 'new 72') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 72) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 72) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 72 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 72 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_k b FULL JOIN docs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g UNION ALL SELECT op, id, body FROM audit_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main DISABLE TRIGGER logged;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER logged;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main DISABLE TRIGGER audited;
ALTER TABLE docs_on_f DISABLE TRIGGER audited;
ALTER TABLE docs_on_g DISABLE TRIGGER audited;
ALTER TABLE docs_on_k DISABLE TRIGGER audited;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER audited;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (80, 'new 80') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (80, 'new 80') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 80) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 80) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 80 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 80 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (81, 'new 81') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (81, 'new 81') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 81) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 81) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 81 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 81 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (82, 'new 82') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (82, 'new 82') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 82) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 82) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 82 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 82 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_k b FULL JOIN docs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g UNION ALL SELECT op, id, body FROM audit_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE ALWAYS TRIGGER audited;
ALTER TABLE docs_on_f ENABLE ALWAYS TRIGGER audited;
ALTER TABLE docs_on_g ENABLE ALWAYS TRIGGER audited;
ALTER TABLE docs_on_k ENABLE ALWAYS TRIGGER audited;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE ALWAYS TRIGGER audited;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE REPLICA TRIGGER bump;
ALTER TABLE docs_on_f ENABLE REPLICA TRIGGER bump;
ALTER TABLE docs_on_g ENABLE REPLICA TRIGGER bump;
ALTER TABLE docs_on_k ENABLE REPLICA TRIGGER bump;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE REPLICA TRIGGER bump;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (90, 'new 90') RETURNING rev;
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (90, 'new 90') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 90) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 90) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 90 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 90 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (91, 'new 91') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (91, 'new 91') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 91) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 91) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 91 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 91 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (92, 'new 92') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (92, 'new 92') RETURNING rev;
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 92) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 92) RETURNING id, rev \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 92 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 92 RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_k b FULL JOIN docs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g UNION ALL SELECT op, id, body FROM audit_on_k) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main ENABLE TRIGGER bump;
ALTER TABLE docs_on_f ENABLE TRIGGER bump;
ALTER TABLE docs_on_g ENABLE TRIGGER bump;
ALTER TABLE docs_on_k ENABLE TRIGGER bump;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs ENABLE TRIGGER bump;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER audited ON docs_on_main;
DROP TRIGGER audited ON docs_on_f;
DROP TRIGGER audited ON docs_on_g;
DROP TRIGGER audited ON docs_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER audited ON docs;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_m (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_m (op text, id int, body text);
CREATE TRIGGER early AFTER INSERT ON docs_on_m FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_m');
CREATE TRIGGER bump BEFORE UPDATE ON docs_on_m FOR EACH ROW EXECUTE FUNCTION bump();
CREATE TRIGGER logged AFTER INSERT OR UPDATE OR DELETE ON docs_on_m FOR EACH ROW EXECUTE FUNCTION log_row('audit_on_m');
ALTER TABLE docs_on_m DISABLE TRIGGER USER;
ALTER TABLE docs_on_m ENABLE TRIGGER logged;
ALTER TABLE docs_on_m ENABLE TRIGGER USER;
ALTER TABLE docs_on_m DISABLE TRIGGER ALL;
ALTER TABLE docs_on_m ENABLE TRIGGER ALL;
ALTER TRIGGER logged ON docs_on_m RENAME TO audited;
ALTER TABLE docs_on_m DISABLE TRIGGER audited;
ALTER TABLE docs_on_m ENABLE ALWAYS TRIGGER audited;
ALTER TABLE docs_on_m ENABLE REPLICA TRIGGER bump;
ALTER TABLE docs_on_m ENABLE TRIGGER bump;
DROP TRIGGER audited ON docs_on_m;
SET session_replication_role = replica;
INSERT INTO docs_on_m SELECT * FROM docs_on_main;
CREATE TABLE docs_on_base_of_m AS SELECT * FROM docs_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE docs_on_m SET body = 'm' WHERE id = 3 RETURNING body, rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE docs SET body = 'm' WHERE id = 3 RETURNING body, rev;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_m (id, body) VALUES (99, 'm99') RETURNING rev;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO docs (id, body) VALUES (99, 'm99') RETURNING rev;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM docs_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM docs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_f b FULL JOIN docs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_g b FULL JOIN docs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_k b FULL JOIN docs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM docs_on_m b FULL JOIN docs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'docs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT * FROM (SELECT op, id, body FROM audit_on_main UNION ALL SELECT op, id, body FROM audit_on_f UNION ALL SELECT op, id, body FROM audit_on_g UNION ALL SELECT op, id, body FROM audit_on_k UNION ALL SELECT op, id, body FROM audit_on_m) l ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
SELECT op, id, body FROM audit ORDER BY 1, 2, 3;
\c
SET client_min_messages = warning;
DROP TABLE docs_on_main, audit_on_main, audit, docs, docs_on_f, audit_on_f, docs_on_base_of_f, docs_on_g, audit_on_g, docs_on_base_of_g, docs_on_k, audit_on_k, docs_on_base_of_k, docs_on_m, audit_on_m, docs_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION bump(), log_row();
