\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_set_expression;
DROP ROLE IF EXISTS rb_se_owner;
CREATE DATABASE rb_set_expression;
CREATE ROLE rb_se_owner LOGIN;
\c rb_set_expression :"boot"
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION public.own(x int) RETURNS int IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN IF current_user <> 'rb_se_owner' THEN RAISE EXCEPTION 'ran as %', current_user; END IF; RETURN x; END $$;
CREATE TABLE u (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a) STORED, CONSTRAINT u_g UNIQUE (g) DEFERRABLE);
INSERT INTO u (id, a, b) VALUES (1, 1, 1), (2, 2, 2);
CREATE TABLE x (id int PRIMARY KEY, a int, b int, k text, g int GENERATED ALWAYS AS (a) STORED);
CREATE UNIQUE INDEX x_abs ON x (abs(g));
CREATE UNIQUE INDEX x_where ON x (k) WHERE g > 100;
INSERT INTO x (id, a, b, k) VALUES (1, 1, 1, 'k'), (2, 2, 2, 'l');
CREATE TABLE r (id int PRIMARY KEY, a int, b int, g int4range GENERATED ALWAYS AS (int4range(a, a + 5)) STORED, CONSTRAINT r_g EXCLUDE USING gist (g WITH &&));
INSERT INTO r (id, a, b) VALUES (1, 1, 1), (2, 20, 20);
CREATE TABLE p (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a) STORED, h int GENERATED ALWAYS AS (b) STORED, CONSTRAINT p_gh UNIQUE (g, h));
INSERT INTO p (id, a, b) VALUES (1, 1, 1), (2, 2, 1);
CREATE TABLE k (a int, b int, n int, v int GENERATED ALWAYS AS (a) VIRTUAL, g int GENERATED ALWAYS AS (a * 2) STORED, PRIMARY KEY (g));
INSERT INTO k (a, b, n) VALUES (1, 1, 0), (2, 2, 0);
ALTER TABLE k OWNER TO rb_se_owner;
CREATE TABLE d (a int, b int, g int GENERATED ALWAYS AS (a) STORED, PRIMARY KEY (g));
INSERT INTO d (a, b) VALUES (1, 1), (2, 2);
CREATE TABLE o (id int PRIMARY KEY, a text, g text GENERATED ALWAYS AS (a) STORED CONSTRAINT o_g UNIQUE);
INSERT INTO o (id, a) VALUES (1, 'pa'), (2, 'pb');
SELECT rowbranch.enable(t) FROM unnest('{u,x,r,p,k,d,o}'::regclass[]) t \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT rowbranch.create_branch('f');
GRANT USAGE ON SCHEMA rowbranch TO rb_se_owner;
UPDATE o SET a = 'zz' WHERE id = 2;
\c
SET rowbranch.branch = 'f';
INSERT INTO u (id, a, b) VALUES (3, 3, 1);
INSERT INTO x (id, a, b, k) VALUES (3, 3, -1, 'k');
INSERT INTO r (id, a, b) VALUES (3, 40, 3);
INSERT INTO p (id, a, b) VALUES (3, 3, 2);
INSERT INTO k (a, b, n) VALUES (3, 1, 0);
INSERT INTO d (a, b) VALUES (3, 5), (4, 5);
DELETE FROM d WHERE a = 3;
UPDATE o SET a = 'qq' WHERE id = 2;
\c
\set VERBOSITY default
ALTER TABLE u ALTER COLUMN g SET EXPRESSION AS (b);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE x ALTER COLUMN g SET EXPRESSION AS (b);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE x ALTER COLUMN g SET EXPRESSION AS (id + 200);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE r ALTER COLUMN g SET EXPRESSION AS (int4range(b, b + 5));
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
ALTER TABLE o ALTER COLUMN g SET EXPRESSION AS (left(a, 1));
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
SELECT string_agg(g::text, ',' ORDER BY id) FROM u;
SELECT string_agg(g::text, ',' ORDER BY id) FROM x;
SELECT string_agg(g::text, ',' ORDER BY id) FROM r;
\c
ALTER TABLE p ALTER COLUMN g SET EXPRESSION AS (b), ALTER COLUMN h SET EXPRESSION AS (a);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(format('%s:%s', g, h), ',' ORDER BY id) FROM p;
\c
\set VERBOSITY default
ALTER TABLE k ALTER COLUMN v SET EXPRESSION AS (a + 1), ALTER COLUMN g SET EXPRESSION AS (b);
\set VERBOSITY sqlstate
\c
ALTER TABLE k ALTER COLUMN a SET EXPRESSION AS (b);
\c
ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (b), ALTER COLUMN g SET EXPRESSION AS (a * 3);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(g::text, ',' ORDER BY a) FROM k;
\c
SET rowbranch.branch = 'f';
UPDATE k SET n = 5 WHERE a = 1;
\c
\set VERBOSITY default
ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (a * 10 + n);
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
DELETE FROM k WHERE a = 2;
\c rb_set_expression rb_se_owner
ALTER TABLE k ALTER COLUMN g SET EXPRESSION AS (public.own(a) * 10);
\c rb_set_expression :"boot"
SET rowbranch.branch = 'f';
SELECT string_agg(g::text, ',' ORDER BY a) FROM k;
SELECT op, pk FROM rowbranch.diff('f') WHERE tbl = 'k'::regclass ORDER BY (pk ->> 'g')::int;
\c
ALTER TABLE d ALTER COLUMN g SET EXPRESSION AS (CASE WHEN tableoid > 0 THEN a END);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(g::text, ',' ORDER BY a) FROM d;
\c
ALTER TABLE d ALTER COLUMN g SET EXPRESSION AS (b);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(g::text, ',' ORDER BY a) FROM d;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_set_expression;
DROP OWNED BY rb_se_owner;
DROP ROLE rb_se_owner;
