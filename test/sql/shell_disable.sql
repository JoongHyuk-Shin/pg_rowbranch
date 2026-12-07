\set VERBOSITY sqlstate
SET client_min_messages = warning;
SELECT current_user AS boot \gset
CREATE ROLE rb_dis_bob LOGIN;
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION keep() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;
BEGIN;
CREATE TABLE ident_p (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, code text, n int, note text) WITH (fillfactor = 70);
CREATE UNIQUE INDEX ident_p_code ON ident_p (code) NULLS NOT DISTINCT;
CREATE TRIGGER off_before BEFORE INSERT ON ident_p FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident_p DISABLE TRIGGER off_before;
CREATE TRIGGER always_on BEFORE INSERT ON ident_p FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident_p ENABLE ALWAYS TRIGGER always_on;
COMMENT ON COLUMN ident_p.note IS 'a note';
GRANT SELECT (code) ON ident_p TO rb_dis_bob;
INSERT INTO ident_p (code, n) VALUES ('a', 1), ('b', 2), (NULL, 3), ('d', 4);
COMMIT;
BEGIN;
CREATE TABLE ident (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, code text, n int, note text) WITH (fillfactor = 70);
CREATE UNIQUE INDEX ident_code ON ident (code) NULLS NOT DISTINCT;
CREATE TRIGGER off_before BEFORE INSERT ON ident FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident DISABLE TRIGGER off_before;
CREATE TRIGGER always_on BEFORE INSERT ON ident FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident ENABLE ALWAYS TRIGGER always_on;
COMMENT ON COLUMN ident.note IS 'a note';
GRANT SELECT (code) ON ident TO rb_dis_bob;
INSERT INTO ident (code, n) VALUES ('a', 1), ('b', 2), (NULL, 3), ('d', 4);
COMMIT;
SELECT rowbranch.enable('ident') \g /dev/null
BEGIN;
ALTER TABLE ident_p ADD CONSTRAINT ident_p_n_key UNIQUE (n);
CREATE TRIGGER late AFTER INSERT ON ident_p FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident_p DISABLE TRIGGER late;
COMMENT ON COLUMN ident_p.code IS 'the code';
CREATE VIEW ident_p_late AS SELECT code, n FROM ident_p WHERE n > 1;
DELETE FROM ident_p WHERE n = 2;
UPDATE ident_p SET note = 'main' WHERE n = 4;
COMMIT;
BEGIN;
ALTER TABLE ident ADD CONSTRAINT ident_n_key UNIQUE (n);
CREATE TRIGGER late AFTER INSERT ON ident FOR EACH ROW EXECUTE FUNCTION keep();
ALTER TABLE ident DISABLE TRIGGER late;
COMMENT ON COLUMN ident.code IS 'the code';
CREATE VIEW ident_late AS SELECT code, n FROM ident WHERE n > 1;
DELETE FROM ident WHERE n = 2;
UPDATE ident SET note = 'main' WHERE n = 4;
COMMIT;
SELECT rowbranch.create_branch('g') \g /dev/null
SET rowbranch.branch = 'g';
INSERT INTO ident (code, n) VALUES ('g', 7);
DELETE FROM ident WHERE n = 1;
UPDATE ident SET note = 'g' WHERE n = 4;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('g') \g /dev/null
SELECT nextval(pg_get_serial_sequence('ident_p', 'id')) \g /dev/null
SELECT rowbranch.disable('ident');
CREATE FUNCTION pg_temp.shape(t text) RETURNS SETOF text LANGUAGE plpgsql AS $f$
BEGIN
  RETURN QUERY SELECT concat_ws('|', 'col', a.attname, format_type(a.atttypid, a.atttypmod), a.attnotnull, a.attidentity, coalesce(pg_get_expr(d.adbin, d.adrelid), '-'),
               coalesce(col_description(a.attrelid, a.attnum), '-'), coalesce(a.attacl::text, '-'))
          FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
         WHERE a.attrelid = t::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
  RETURN QUERY SELECT concat_ws('|', 'idx', indexname, indexdef) FROM pg_indexes WHERE schemaname = 'public' AND tablename = t ORDER BY indexname;
  RETURN QUERY SELECT concat_ws('|', 'con', conname, contype, pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid = t::regclass ORDER BY conname;
  RETURN QUERY SELECT concat_ws('|', 'trg', tgname, tgenabled, pg_get_triggerdef(oid)) FROM pg_trigger WHERE tgrelid = t::regclass AND NOT tgisinternal ORDER BY tgname;
  RETURN QUERY SELECT concat_ws('|', 'rel', relkind, array(SELECT format('%s=%s', a.grantee::regrole, a.privilege_type) FROM aclexplode(coalesce(relacl, acldefault('r', relowner))) a ORDER BY 1),
               coalesce(reloptions::text, '-'), coalesce(obj_description(oid, 'pg_class'), '-'),
               coalesce(pg_get_serial_sequence(t, 'id'), '')) FROM pg_class WHERE oid = t::regclass;
  RETURN QUERY EXECUTE format('SELECT concat_ws(%L, %L, coalesce(v.code, %L), v.n) FROM %I v ORDER BY v.code NULLS FIRST', '|', 'view', '', t || '_late');
  RETURN QUERY EXECUTE format('SELECT concat_ws(%L, %L, to_jsonb(r)) FROM %I r ORDER BY r.id', '|', 'row', t);
END
$f$;
SELECT (SELECT count(*) FROM (SELECT n, line FROM pg_temp.shape('ident') WITH ORDINALITY s(line, n) EXCEPT ALL SELECT n, replace(line, 'ident_p', 'ident') FROM pg_temp.shape('ident_p') WITH ORDINALITY s(line, n)) d) AS only_disabled,
       (SELECT count(*) FROM (SELECT n, replace(line, 'ident_p', 'ident') FROM pg_temp.shape('ident_p') WITH ORDINALITY s(line, n) EXCEPT ALL SELECT n, line FROM pg_temp.shape('ident') WITH ORDINALITY s(line, n)) d) AS only_plain,
       (SELECT count(*) FROM pg_temp.shape('ident_p')) AS plain_lines;
DROP FUNCTION pg_temp.shape(text);
SET rowbranch.branch = 'gone';
INSERT INTO ident (id, code) VALUES (99, 'x');
RESET rowbranch.branch;
INSERT INTO ident_p (id, code) VALUES (99, 'x');
SET rowbranch.branch = 'gone';
INSERT INTO ident (code, n) VALUES (NULL, 9);
RESET rowbranch.branch;
INSERT INTO ident_p (code, n) VALUES (NULL, 9);
SET rowbranch.branch = 'gone';
INSERT INTO ident (code, n) VALUES ('e', 4);
RESET rowbranch.branch;
INSERT INTO ident_p (code, n) VALUES ('e', 4);
SET rowbranch.branch = 'gone';
INSERT INTO ident (code, n) VALUES ('e', 5) RETURNING id, code, n;
RESET rowbranch.branch;
INSERT INTO ident_p (code, n) VALUES ('e', 5) RETURNING id, code, n;
CREATE SCHEMA a;
CREATE SCHEMA b;
CREATE TABLE a.dup (id int PRIMARY KEY, code text UNIQUE, n int);
CREATE INDEX dup_n ON a.dup (n);
INSERT INTO a.dup VALUES (1, 'x', 1);
SELECT rowbranch.enable('a.dup') \g /dev/null
CREATE TABLE b.dup (id int PRIMARY KEY, code text UNIQUE, n int);
CREATE INDEX dup_n ON b.dup (n);
INSERT INTO b.dup VALUES (1, 'x', 1);
SELECT rowbranch.enable('b.dup') \g /dev/null
REVOKE TRUNCATE ON b.dup FROM :"boot";
SELECT count(*) AS storage_names FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relname IN ('dup_pkey1', 'dup_code_key1', 'dup_n1');
SELECT rowbranch.disable('b.dup') \g /dev/null
SELECT indexname || ' ' || indexdef AS index FROM pg_indexes WHERE schemaname = 'b' ORDER BY 1;
SELECT conname || ' ' || pg_get_constraintdef(oid) AS constraint FROM pg_constraint WHERE conrelid = 'b.dup'::regclass AND contype IN ('p', 'u') ORDER BY 1;
SELECT coalesce(reloptions::text, 'none') AS reloptions FROM pg_class WHERE oid = 'b.dup'::regclass;
SELECT count(*) AS truncate_grants FROM pg_class c, aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a WHERE c.oid = 'b.dup'::regclass AND a.privilege_type = 'TRUNCATE';
SELECT rowbranch.create_branch('h');
SET rowbranch.branch = 'h';
INSERT INTO a.dup VALUES (2, 'y', 2);
RESET rowbranch.branch;
SELECT rowbranch.merge('h');
SELECT rowbranch.drop_branch('h');
SELECT count(*) FROM a.dup;
CREATE TABLE kinds (id int PRIMARY KEY);
INSERT INTO kinds VALUES (1);
CREATE TABLE sw_p (id int PRIMARY KEY, kind int REFERENCES kinds, n int);
CREATE TRIGGER t_one BEFORE INSERT ON sw_p FOR EACH ROW EXECUTE FUNCTION keep();
CREATE TRIGGER t_two BEFORE INSERT ON sw_p FOR EACH ROW EXECUTE FUNCTION keep();
INSERT INTO sw_p VALUES (1, 1, 0);
CREATE TABLE sw (id int PRIMARY KEY, kind int REFERENCES kinds, n int);
CREATE TRIGGER t_one BEFORE INSERT ON sw FOR EACH ROW EXECUTE FUNCTION keep();
CREATE TRIGGER t_two BEFORE INSERT ON sw FOR EACH ROW EXECUTE FUNCTION keep();
INSERT INTO sw VALUES (1, 1, 0);
SELECT rowbranch.enable('sw') \g /dev/null
ALTER TABLE sw_p DISABLE TRIGGER ALL;
ALTER TABLE sw_p ENABLE ALWAYS TRIGGER t_two;
ALTER TABLE sw DISABLE TRIGGER ALL;
ALTER TABLE sw ENABLE ALWAYS TRIGGER t_two;
SELECT rowbranch.disable('sw') \g /dev/null
SELECT 'sw' AS t, string_agg(tgname || '=' || tgenabled::text, ' ' ORDER BY tgname) AS triggers FROM pg_trigger WHERE tgrelid = 'sw'::regclass AND NOT tgisinternal;
SELECT 'sw' AS t, string_agg(tgenabled::text, '' ORDER BY tgenabled) AS internal FROM pg_trigger WHERE tgrelid = 'sw'::regclass AND tgisinternal;
INSERT INTO sw VALUES (2, 9, 0) RETURNING id;
SELECT 'sw_p' AS t, string_agg(tgname || '=' || tgenabled::text, ' ' ORDER BY tgname) AS triggers FROM pg_trigger WHERE tgrelid = 'sw_p'::regclass AND NOT tgisinternal;
SELECT 'sw_p' AS t, string_agg(tgenabled::text, '' ORDER BY tgenabled) AS internal FROM pg_trigger WHERE tgrelid = 'sw_p'::regclass AND tgisinternal;
INSERT INTO sw_p VALUES (2, 9, 0) RETURNING id;
CREATE TABLE parent (id int PRIMARY KEY);
CREATE TABLE kid (id int PRIMARY KEY, parent_id int CONSTRAINT kid_parent_fk REFERENCES parent);
INSERT INTO parent VALUES (1), (2);
SELECT rowbranch.enable('parent') \g /dev/null
SELECT rowbranch.disable('parent');
ALTER TABLE kid DROP CONSTRAINT kid_parent_fk;
CREATE MATERIALIZED VIEW parents AS SELECT id FROM parent;
SELECT rowbranch.disable('parent');
SELECT count(*) AS still_enabled FROM rowbranch.enabled WHERE user_rel = 'parent'::regclass;
DROP MATERIALIZED VIEW parents;
GRANT USAGE ON SCHEMA rowbranch TO rb_dis_bob;
SET SESSION AUTHORIZATION rb_dis_bob;
SELECT rowbranch.disable('parent');
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION rb_dis_bob;
SELECT rowbranch.disable_body('parent');
RESET SESSION AUTHORIZATION;
SELECT rowbranch.disable('kid');
DELETE FROM parent WHERE id = 2;
SELECT rowbranch.disable('parent') \g /dev/null
SELECT rowbranch.disable('a.dup') \g /dev/null
DROP EXTENSION pg_rowbranch;
SELECT (SELECT count(*) FROM ident) AS ident, (SELECT count(*) FROM a.dup) AS a_dup, (SELECT count(*) FROM b.dup) AS b_dup, (SELECT count(*) FROM parent) AS parent;
SELECT count(*) AS disabled_left FROM pg_class WHERE relname LIKE 'disabled\_%';
DROP SCHEMA rowbranch;
DROP VIEW ident_late, ident_p_late;
DROP TABLE ident, ident_p, a.dup, b.dup, sw, sw_p, kinds, kid, parent;
DROP SCHEMA a, b;
DROP FUNCTION keep();
DROP ROLE rb_dis_bob;
