\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION log_tables() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE added int := 0; removed int := 0; seen text := ''; BEGIN IF TG_OP <> 'DELETE' THEN SELECT count(*), coalesce(string_agg(id || ':' || body, ',' ORDER BY id), '') INTO added, seen FROM new_rows; END IF; IF TG_OP <> 'INSERT' THEN SELECT count(*), seen || ' <- ' || coalesce(string_agg(id || ':' || body, ',' ORDER BY id), '') INTO removed, seen FROM old_rows; END IF; EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP || ' ' || TG_LEVEL, added * 100 + removed, seen; RETURN NULL; END $$;
CREATE FUNCTION log_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN EXECUTE format('INSERT INTO %I VALUES ($1, $2, $3)', TG_ARGV[0]) USING TG_NAME || ' ' || TG_OP, 0, TG_WHEN || ' ' || TG_LEVEL; RETURN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_main (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_main (op text, id int, body text);
INSERT INTO docs_on_main (id, body) SELECT k, 'b' || k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE docs (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit (op text, id int, body text);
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
CREATE TABLE memos (id int PRIMARY KEY, body text NOT NULL);
CREATE TABLE memos_log (op text, id int, body text);
CREATE TRIGGER memo_rows AFTER INSERT ON memos REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('memos_log');
CREATE TABLE memos_plain (id int PRIMARY KEY, body text NOT NULL);
CREATE TABLE memos_plain_log (op text, id int, body text);
CREATE TRIGGER memo_rows AFTER INSERT ON memos_plain REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('memos_plain_log');
\o
\c
SET client_min_messages = warning;
INSERT INTO memos_plain VALUES (1, 'a'), (2, 'b');
UPDATE memos_plain SET body = 'c' WHERE id = 1;
TRUNCATE memos_plain;
SELECT op, id, body FROM memos_plain_log ORDER BY 1, 3;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('memos');
\o
\c
SET client_min_messages = warning;
INSERT INTO memos VALUES (1, 'a'), (2, 'b');
UPDATE memos SET body = 'c' WHERE id = 1;
TRUNCATE memos;
SELECT op, id, body FROM memos_log ORDER BY 1, 3;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE docs_on_f (id int PRIMARY KEY, body text NOT NULL, rev int NOT NULL DEFAULT 0);
CREATE TABLE audit_on_f (op text, id int, body text);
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
UPDATE docs_on_f SET body = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER ins_rows AFTER INSERT ON docs_on_main REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_main');
CREATE TRIGGER ins_rows AFTER INSERT ON docs_on_f REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_f');
CREATE TRIGGER ins_rows AFTER INSERT ON docs_on_g REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER ins_rows AFTER INSERT ON docs REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER upd_rows AFTER UPDATE ON docs_on_main REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_main');
CREATE TRIGGER upd_rows AFTER UPDATE ON docs_on_f REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_f');
CREATE TRIGGER upd_rows AFTER UPDATE ON docs_on_g REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER upd_rows AFTER UPDATE ON docs REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER del_rows AFTER DELETE ON docs_on_main REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_main');
CREATE TRIGGER del_rows AFTER DELETE ON docs_on_f REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_f');
CREATE TRIGGER del_rows AFTER DELETE ON docs_on_g REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER del_rows AFTER DELETE ON docs REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit');
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE TRIGGER upd_each AFTER UPDATE ON docs_on_main REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables('audit_on_main');
CREATE TRIGGER upd_each AFTER UPDATE ON docs_on_f REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables('audit_on_f');
CREATE TRIGGER upd_each AFTER UPDATE ON docs_on_g REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables('audit_on_g');
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TRIGGER upd_each AFTER UPDATE ON docs REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables('audit');
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (20, 'a'), (20 + 1, 'b'), (20 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (20, 'a'), (20 + 1, 'b'), (20 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = body || '+' WHERE id IN (1, 2, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_main SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
UPDATE docs SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id IN (3, 20 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id IN (3, 20 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO docs_on_main (id, body) VALUES (4, 'up'), (20 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO docs (id, body) VALUES (4, 'up'), (20 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_main WHERE id = 998;
\c
SET client_min_messages = warning;
DELETE FROM docs WHERE id = 998;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (30, 'a'), (30 + 1, 'b'), (30 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (30, 'a'), (30 + 1, 'b'), (30 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = body || '+' WHERE id IN (1, 2, 30) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 30) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_f SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE docs SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id IN (3, 30 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id IN (3, 30 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO docs_on_f (id, body) VALUES (4, 'up'), (30 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO docs (id, body) VALUES (4, 'up'), (30 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_f WHERE id = 998;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM docs WHERE id = 998;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (40, 'a'), (40 + 1, 'b'), (40 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (40, 'a'), (40 + 1, 'b'), (40 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 2, 40) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 40) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id IN (3, 40 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id IN (3, 40 + 1) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (4, 'up'), (40 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (4, 'up'), (40 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 998;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 998;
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
CREATE TRIGGER ins_rows AFTER INSERT ON docs_on_k REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_k');
CREATE TRIGGER upd_rows AFTER UPDATE ON docs_on_k REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_k');
CREATE TRIGGER del_rows AFTER DELETE ON docs_on_k REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION log_tables('audit_on_k');
CREATE TRIGGER upd_each AFTER UPDATE ON docs_on_k REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH ROW EXECUTE FUNCTION log_tables('audit_on_k');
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
INSERT INTO docs_on_k (id, body) VALUES (50, 'a'), (50 + 1, 'b'), (50 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO docs (id, body) VALUES (50, 'a'), (50 + 1, 'b'), (50 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_k SET body = body || '+' WHERE id IN (1, 2, 50) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 50) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_k SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE docs SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
DELETE FROM docs_on_k WHERE id IN (3, 50 + 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM docs WHERE id IN (3, 50 + 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_k (id, body) VALUES (4, 'up'), (50 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO docs (id, body) VALUES (4, 'up'), (50 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_k WHERE id = 998;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM docs WHERE id = 998;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP TRIGGER upd_each ON docs_on_main;
DROP TRIGGER upd_each ON docs_on_f;
DROP TRIGGER upd_each ON docs_on_g;
DROP TRIGGER upd_each ON docs_on_k;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TRIGGER upd_each ON docs;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE docs_on_main DISABLE TRIGGER del_rows;
ALTER TABLE docs_on_f DISABLE TRIGGER del_rows;
ALTER TABLE docs_on_g DISABLE TRIGGER del_rows;
ALTER TABLE docs_on_k DISABLE TRIGGER del_rows;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE docs DISABLE TRIGGER del_rows;
\o
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (60, 'a'), (60 + 1, 'b'), (60 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (60, 'a'), (60 + 1, 'b'), (60 + 2, 'c') RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = body || '+' WHERE id IN (1, 2, 60) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = body || '+' WHERE id IN (1, 2, 60) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE docs_on_g SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE docs SET body = 'none' WHERE id = 999;
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id IN (3, 60 + 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id IN (3, 60 + 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO docs_on_g (id, body) VALUES (4, 'up'), (60 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO docs (id, body) VALUES (4, 'up'), (60 + 5, 'in') ON CONFLICT (id) DO UPDATE SET body = EXCLUDED.body RETURNING id, body \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
DELETE FROM docs_on_g WHERE id = 998;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM docs WHERE id = 998;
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
DROP TABLE docs_on_main, audit_on_main, audit, docs, memos_log, memos_plain, memos_plain_log, memos, docs_on_f, audit_on_f, docs_on_base_of_f, docs_on_g, audit_on_g, docs_on_base_of_g, docs_on_k, audit_on_k, docs_on_base_of_k;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION log_tables(), log_statement();
