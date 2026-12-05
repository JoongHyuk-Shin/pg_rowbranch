\set VERBOSITY sqlstate
SELECT current_user AS boot \gset
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE ROLE bob;
CREATE TABLE things (id serial PRIMARY KEY, val text NOT NULL DEFAULT 'none', code text UNIQUE, n int CHECK (n >= 0));
CREATE INDEX things_n ON things (n);
CREATE TABLE things_log (what text);
CREATE FUNCTION things_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO things_log VALUES (TG_OP); RETURN NEW; END $$;
CREATE TRIGGER noted AFTER INSERT ON things FOR EACH ROW EXECUTE FUNCTION things_note();
INSERT INTO things (val, code, n) SELECT 'v' || k, 'c' || k, k FROM generate_series(1, 5) k;
GRANT SELECT, UPDATE ON things TO bob;
CREATE VIEW things_view AS SELECT id, val FROM things WHERE n > 2;
CREATE TABLE things_p (id serial PRIMARY KEY, val text NOT NULL DEFAULT 'none', code text UNIQUE, n int CHECK (n >= 0));
CREATE INDEX things_p_n ON things_p (n);
CREATE TABLE things_p_log (what text);
CREATE FUNCTION things_p_note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO things_p_log VALUES (TG_OP); RETURN NEW; END $$;
CREATE TRIGGER noted AFTER INSERT ON things_p FOR EACH ROW EXECUTE FUNCTION things_p_note();
INSERT INTO things_p (val, code, n) SELECT 'v' || k, 'c' || k, k FROM generate_series(1, 5) k;
GRANT SELECT, UPDATE ON things_p TO bob;
CREATE VIEW things_p_view AS SELECT id, val FROM things_p WHERE n > 2;
SELECT rowbranch.enable('things');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO things_p (val, code, n) VALUES ('new', 'c6', 6) RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO things (val, code, n) VALUES ('new', 'c6', 6) RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE things_p SET val = 'changed' WHERE id = 2 RETURNING val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE things SET val = 'changed' WHERE id = 2 RETURNING val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM things_p WHERE id = 3 RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM things WHERE id = 3 RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things_p ADD COLUMN extra int DEFAULT 7;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things ADD COLUMN extra int DEFAULT 7;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX things_p_extra ON things_p (extra);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX things_extra ON things (extra);
\o
\c
SET client_min_messages = warning;
\o /dev/null
COMMENT ON TABLE things_p IS 'kept';
\o
\c
SET client_min_messages = warning;
\o /dev/null
COMMENT ON TABLE things IS 'kept';
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things_p ADD CONSTRAINT things_p_extra_small CHECK (extra < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE things ADD CONSTRAINT things_extra_small CHECK (extra < 100);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE things SET val = 'from f' WHERE id = 4;
INSERT INTO things (val, code, n) VALUES ('f7', 'c7', 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE things_p SET val = 'from f' WHERE id = 4;
INSERT INTO things_p (val, code, n) VALUES ('f7', 'c7', 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('things');
\o
\c
SET client_min_messages = warning;
SELECT val FROM things WHERE id = 4;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('things_p');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('things');
\o
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_p r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things_p'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things_p' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things_p'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things_p'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things_p' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things_p', 'id') FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things', 'id') FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT * FROM things_p_view ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM things_view ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO things_p (val, code, n) VALUES ('after', 'c8', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
INSERT INTO things (val, code, n) VALUES ('after', 'c8', 8) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO things_p (id, val, code, n) VALUES (1, 'dup', 'c9', 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
INSERT INTO things (id, val, code, n) VALUES (1, 'dup', 'c9', 9);
\c
SET client_min_messages = warning;
INSERT INTO things_p (val, code, n) VALUES ('dupcode', 'c1', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
INSERT INTO things (val, code, n) VALUES ('dupcode', 'c1', 1);
\c
SET client_min_messages = warning;
INSERT INTO things_p (val, code, n) VALUES ('neg', 'c10', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
INSERT INTO things (val, code, n) VALUES ('neg', 'c10', -1);
\c
SET client_min_messages = warning;
INSERT INTO things_p (code, n) VALUES ('c11', 11) RETURNING val, extra;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
INSERT INTO things (code, n) VALUES ('c11', 11) RETURNING val, extra;
\c
SET client_min_messages = warning;
UPDATE things_p SET val = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
UPDATE things SET val = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT what, count(*) FROM things_p_log GROUP BY 1 ORDER BY 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SELECT what, count(*) FROM things_log GROUP BY 1 ORDER BY 1;
\c
SET client_min_messages = warning;
ALTER TABLE things_p ADD COLUMN a int, ALTER COLUMN val SET DEFAULT 'x';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
ALTER TABLE things ADD COLUMN a int, ALTER COLUMN val SET DEFAULT 'x';
\c
SET client_min_messages = warning;
REINDEX TABLE things_p;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
REINDEX TABLE things;
\c
SET client_min_messages = warning;
SELECT count(*) FROM things_p TABLESAMPLE BERNOULLI (100);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SELECT count(*) FROM things TABLESAMPLE BERNOULLI (100);
\c
SET client_min_messages = warning;
SELECT DISTINCT tableoid = 'things_p'::regclass FROM things_p;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SELECT DISTINCT tableoid = 'things'::regclass FROM things;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE things_p SET val = 'bob' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SET SESSION AUTHORIZATION bob;
UPDATE things SET val = 'bob' WHERE id = 1 RETURNING val;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
DELETE FROM things_p WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SET SESSION AUTHORIZATION bob;
DELETE FROM things WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_p r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'nosuch';
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('things');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE things SET val = 'from g' WHERE id = 5;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE things_p SET val = 'from g' WHERE id = 5;
\o
\c
SET client_min_messages = warning;
SELECT val FROM things WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
SELECT rowbranch.disable('things');
\o
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_p r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things_p'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things_p' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things_p'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things_p'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things_p' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things_p', 'id') FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things', 'id') FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT * FROM things_p_view ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM things_view ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DROP EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT relkind, relpersistence FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things_p r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM things r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things_p'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, coalesce(pg_get_expr(d.adbin, d.adrelid), '-') FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'things'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things_p' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT indexname, indexdef FROM pg_indexes WHERE schemaname = 'public' AND tablename = 'things' ORDER BY indexname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things_p'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT conname, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'things'::regclass ORDER BY conname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things_p'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT tgname, pg_get_triggerdef(oid) FROM pg_trigger WHERE tgrelid = 'things'::regclass AND NOT tgisinternal ORDER BY tgname;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things_p' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE grantee WHEN :'boot' THEN 'the bootstrap role' ELSE grantee END AS grantee, privilege_type FROM information_schema.role_table_grants WHERE table_schema = 'public' AND table_name = 'things' ORDER BY 1, 2;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things_p', 'id') FROM pg_class WHERE oid = 'things_p'::regclass;
\c
SET client_min_messages = warning;
SELECT CASE pg_get_userbyid(relowner) WHEN :'boot' THEN 'the bootstrap role' ELSE relowner::regrole::text END AS relowner, obj_description(oid, 'pg_class'), pg_get_serial_sequence('things', 'id') FROM pg_class WHERE oid = 'things'::regclass;
\c
SET client_min_messages = warning;
SELECT * FROM things_p_view ORDER BY id;
\c
SET client_min_messages = warning;
SELECT * FROM things_view ORDER BY id;
\c
SET client_min_messages = warning;
DROP SCHEMA rowbranch;
DROP VIEW things_view, things_p_view;
DROP TABLE things, things_log, things_p, things_p_log;
DROP SEQUENCE IF EXISTS things_id_seq, things_p_id_seq;
DROP FUNCTION things_note(), things_p_note();
DROP OWNED BY bob;
DROP ROLE bob;
