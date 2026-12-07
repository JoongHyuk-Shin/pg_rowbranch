\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_views;
CREATE DATABASE rb_views;
\c rb_views :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SET client_min_messages = warning;
DROP ROLE IF EXISTS rb_views_reader;
DROP ROLE IF EXISTS rb_views_owner;
CREATE ROLE rb_views_reader;
CREATE ROLE rb_views_owner;
CREATE TABLE a (id int PRIMARY KEY, val text NOT NULL);
CREATE TABLE b (id int PRIMARY KEY, a_id int, note text);
INSERT INTO a VALUES (1, 'x'), (2, 'y');
INSERT INTO b VALUES (10, 1, 'n1'), (11, 2, 'n2');
CREATE VIEW guarded WITH (security_barrier = true) AS SELECT id, val FROM a WHERE id > 0 WITH LOCAL CHECK OPTION;
COMMENT ON VIEW guarded IS 'kept';
GRANT SELECT (id) ON guarded TO rb_views_reader;
ALTER VIEW guarded ALTER COLUMN val SET DEFAULT 'dflt';
CREATE VIEW joined AS SELECT a.id, a.val, b.note FROM a JOIN b ON b.a_id = a.id;
GRANT SELECT ON a, b TO rb_views_owner;
ALTER VIEW joined OWNER TO rb_views_owner;
SELECT rowbranch.enable('a');
SELECT rowbranch.enable('b');
SELECT rowbranch.create_branch('f');
\o
\c
SELECT reloptions FROM pg_class WHERE oid = 'guarded'::regclass;
\c
SELECT obj_description('guarded'::regclass, 'pg_class') || ' ' || replace((SELECT attacl FROM pg_attribute WHERE attrelid = 'guarded'::regclass AND attname = 'id')::text, '/' || (SELECT rolname FROM pg_roles WHERE oid = 10), '/superuser') || ' ' || (SELECT relowner::regrole FROM pg_class WHERE oid = 'joined'::regclass);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE a SET val = 'X' WHERE id = 1;
DELETE FROM b WHERE id = 11;
INSERT INTO guarded (id) VALUES (3);
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO guarded VALUES (-1, 'neg');
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || val, ' ' ORDER BY id) FROM guarded;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || val || note, ' ' ORDER BY id) FROM joined;
\c
SELECT string_agg(id || val || note, ' ' ORDER BY id) FROM joined;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
CREATE TABLE w (id int PRIMARY KEY, val text);
CREATE TABLE other (id int);
\o
\c
SET rowbranch.branch = 'main';
CREATE VIEW sys AS SELECT ctid, id FROM w;
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP VIEW sys;
\o
\c
SET rowbranch.branch = 'main';
CREATE MATERIALIZED VIEW mv AS SELECT * FROM w;
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP MATERIALIZED VIEW mv;
\o
\c
SET rowbranch.branch = 'main';
CREATE RULE r AS ON INSERT TO other DO ALSO INSERT INTO w VALUES (NEW.id, 'rule');
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP RULE r ON other;
\o
\c
SET rowbranch.branch = 'main';
CREATE RULE own AS ON INSERT TO w DO ALSO NOTIFY w;
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP RULE own ON w;
\o
\c
SET rowbranch.branch = 'main';
CREATE FUNCTION wcount() RETURNS bigint LANGUAGE sql BEGIN ATOMIC SELECT count(*) FROM w \; END;
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP FUNCTION wcount();
\o
\c
SET rowbranch.branch = 'main';
CREATE POLICY p ON other USING (id IN (SELECT id FROM w));
SELECT rowbranch.enable('w');
\c
SET client_min_messages = warning;
\o /dev/null
DROP POLICY p ON other;
\o
\c
SELECT relnamespace::regnamespace || ' ' || relkind::text FROM pg_class WHERE relname = 'w';
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('w');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE wr (id int PRIMARY KEY, val text);
INSERT INTO wr VALUES (1, 'a');
CREATE VIEW whole AS SELECT wr FROM wr;
SELECT rowbranch.enable('wr');
SELECT rowbranch.create_branch('g');
\o
\c
SET rowbranch.branch = 'g';
INSERT INTO wr VALUES (2, 'b');
SELECT format_type(atttypid, NULL) FROM pg_attribute WHERE attrelid = 'whole'::regclass AND attnum = 1;
SELECT string_agg(wr::text, ' ' ORDER BY (wr).id) FROM whole;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE t (id int PRIMARY KEY);
INSERT INTO t VALUES (1);
\o
\c
CREATE TEMP VIEW tv AS SELECT id FROM t;
SELECT rowbranch.enable('t');
SELECT rowbranch.create_branch('f');
SET rowbranch.branch = 'f';
INSERT INTO t VALUES (2);
SELECT count(*) FROM tv;
RESET rowbranch.branch;
SELECT count(*) FROM tv;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_views;
DROP OWNED BY rb_views_reader, rb_views_owner;
DROP ROLE rb_views_reader, rb_views_owner;
