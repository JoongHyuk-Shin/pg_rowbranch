\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_alter_column;
DROP DATABASE IF EXISTS rb_alter_column_index;
DROP ROLE IF EXISTS rb_ac_reader;
DROP ROLE IF EXISTS rb_ac_owner;
CREATE DATABASE rb_alter_column;
CREATE ROLE rb_ac_reader LOGIN;
CREATE ROLE rb_ac_owner LOGIN;
\c rb_alter_column :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_ac_owner;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int, code text UNIQUE, tag text DEFAULT 'none', len int GENERATED ALWAYS AS (length(val)) STORED, note text);
INSERT INTO items (id, val, n, code) VALUES (1, 'a', 10, 'c1'), (2, 'bb', 20, 'c2');
CREATE VIEW before_n AS SELECT id, n FROM items;
CREATE VIEW before_val AS SELECT id, val FROM items;
CREATE TABLE authors (id int PRIMARY KEY, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text);
INSERT INTO authors VALUES (1, 'ann');
INSERT INTO books VALUES (10, 1, 't');
CREATE TABLE kinds (k text PRIMARY KEY);
INSERT INTO kinds VALUES ('a');
CREATE TABLE tagged (id int PRIMARY KEY, kind text REFERENCES kinds (k));
INSERT INTO tagged VALUES (1, 'a');
CREATE TABLE nn (id int PRIMARY KEY, n int);
INSERT INTO nn VALUES (1, 1), (2, NULL);
CREATE TABLE seen (n int);
GRANT ALL ON seen TO rb_ac_owner;
CREATE FUNCTION who_converts(int) RETURNS text LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (-1); RETURN current_user || $1; END $$;
SET ROLE rb_ac_owner;
CREATE TABLE owned (id int PRIMARY KEY, n int, t text NOT NULL);
INSERT INTO owned VALUES (1, 1, 'a'), (2, 2, 'b');
RESET ROLE;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'authors', 'books', 'tagged', 'nn', 'owned']::regclass[]) t;
CREATE VIEW after_tag AS SELECT id, tag FROM items;
GRANT SELECT (id, note) ON items TO rb_ac_reader;
ALTER TABLE items ALTER COLUMN note SET DEFAULT 'dflt';
COMMENT ON COLUMN items.note IS 'the note';
CREATE FUNCTION count_insert() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO seen VALUES (1); RETURN NULL; END $$;
CREATE TRIGGER count_insert AFTER INSERT ON items FOR EACH STATEMENT EXECUTE FUNCTION count_insert();
SELECT rowbranch.create_branch('f');
\o
\c rb_alter_column rb_ac_reader
\set VERBOSITY default
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN n SET NOT NULL;
\set VERBOSITY sqlstate
\c rb_alter_column :"boot"
ALTER TABLE nn ALTER COLUMN id TYPE bigint;
\c
SET rowbranch.branch = 'f';
SELECT pg_typeof(id) FROM nn WHERE id = 1;
\c
ALTER TABLE books ALTER COLUMN author_id TYPE bigint;
\c
SET rowbranch.branch = 'f';
SELECT pg_typeof(author_id) FROM books;
\c
SET rowbranch.branch = 'main';
ALTER TABLE tagged ALTER COLUMN kind TYPE varchar(10);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN n TYPE bigint;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN tag TYPE varchar(10);
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN n SET STATISTICS 100;
\c
SELECT a.attstattarget FROM pg_attribute a JOIN rowbranch.enabled e ON e.data_rel = a.attrelid WHERE e.user_rel = 'items'::regclass AND a.attname = 'n';
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN note SET STORAGE EXTERNAL;
\c
SELECT string_agg(a.attstorage::text, ',' ORDER BY a.attrelid = e.base_rel) FROM pg_attribute a JOIN rowbranch.enabled e ON a.attrelid IN (e.data_rel, e.base_rel) WHERE e.user_rel = 'items'::regclass AND a.attname = 'note';
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN n SET NOT NULL, ENABLE ROW LEVEL SECURITY;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN rb_seq DROP NOT NULL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN nope TYPE bigint;
\c
SELECT string_agg(format('%s:%s', attname, format_type(atttypid, atttypmod)), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attnum > 0;
SELECT count(*) FROM before_n;
\c
SELECT 'items'::regclass::oid AS items_oid \gset
\c
BEGIN;
ALTER TABLE items ALTER COLUMN note TYPE varchar(10);
ROLLBACK;
\c
SELECT 'items'::regclass::oid = :items_oid AS same_oid;
\c
SELECT format_type(atttypid, atttypmod) FROM pg_attribute WHERE attrelid = 'items'::regclass AND attname = 'note';
\c
ALTER TABLE items ALTER COLUMN note TYPE varchar(10);
\c
SET rowbranch.branch = 'f';
SELECT pg_typeof(note) FROM items LIMIT 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val) VALUES (3, 'ccc') RETURNING note, len;
\c rb_alter_column rb_ac_reader
SET rowbranch.branch = 'f';
SELECT string_agg(note, ',' ORDER BY id) FROM items;
\c rb_alter_column :"boot"
SELECT col_description('items'::regclass, 7);
SELECT count(*) FROM seen;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || n, ',' ORDER BY id) FROM before_n;
SELECT string_agg(val, ',' ORDER BY id) FROM before_val;
SELECT count(*) FROM after_tag;
\c
SET rowbranch.branch = 'f';
UPDATE items SET note = 'eleven char' WHERE id = 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (id, val, code) VALUES (4, 'd', 'c1');
\c
ALTER TABLE items ALTER COLUMN note TYPE varchar(20);
\c
SET rowbranch.branch = 'f';
UPDATE items SET note = 'eleven char' WHERE id = 1 RETURNING note;
\c
ALTER TABLE items ALTER COLUMN note TYPE varchar(20) COLLATE "POSIX";
\c
SET rowbranch.branch = 'f';
SELECT pg_collation_for(note) FROM items WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
UPDATE nn SET n = 2 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE nn SET n = 3 WHERE id = 2;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn ALTER COLUMN n SET NOT NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE nn SET n = 2 WHERE id = 2;
\o
\c
SELECT count(*) FROM rowbranch.diff('f') WHERE tbl = 'nn'::regclass;
SELECT rowbranch.merge('f') > 0;
ALTER TABLE nn ALTER COLUMN n SET NOT NULL;
\c
SET rowbranch.branch = 'f';
INSERT INTO nn VALUES (3, NULL);
\c
ALTER TABLE nn ALTER COLUMN n DROP NOT NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO nn VALUES (5, NULL);
DELETE FROM nn WHERE id = 5;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE nn ALTER COLUMN n SET NOT NULL;
\c
SET rowbranch.branch = 'f';
SELECT count(*) FROM nn WHERE n IS NULL;
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM nn WHERE n IS NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c rb_alter_column rb_ac_owner
ALTER TABLE owned ALTER COLUMN n SET NOT NULL;
ALTER TABLE owned ALTER COLUMN t DROP NOT NULL;
ALTER TABLE owned ALTER COLUMN n TYPE bigint;
ALTER TABLE owned ALTER COLUMN t TYPE varchar(5);
\c
ALTER TABLE owned ALTER COLUMN n TYPE text USING public.who_converts(n::int);
\c
SET rowbranch.branch = 'g';
SELECT string_agg(n, ',' ORDER BY id) FROM owned;
\c
SET rowbranch.branch = 'g';
INSERT INTO owned VALUES (3, 'x', NULL) RETURNING id;
\c
SET rowbranch.branch = 'g';
INSERT INTO owned VALUES (4, NULL, 'y');
\c
ALTER TABLE owned ADD CONSTRAINT owned_t_nn NOT NULL t NOT VALID;
\c
SET rowbranch.branch = 'g';
DELETE FROM owned WHERE id = 3 RETURNING id;
\c
ALTER TABLE owned VALIDATE CONSTRAINT owned_t_nn;
\c rb_alter_column :"boot"
SELECT string_agg(DISTINCT relowner::regrole::text, ',') FROM pg_class WHERE oid IN (SELECT user_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass UNION ALL SELECT data_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass UNION ALL SELECT base_rel FROM rowbranch.enabled WHERE user_rel = 'owned'::regclass);
\c :"testdb" :"boot"
CREATE DATABASE rb_alter_column_index;
\c rb_alter_column_index :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_ac_owner;
CREATE FUNCTION costly(int) RETURNS boolean LANGUAGE plpgsql IMMUTABLE COST 10000 AS $$ BEGIN RETURN $1 <> 0; END $$;
CREATE TABLE shop (id int PRIMARY KEY, qty int NOT NULL, price int NOT NULL, code text NOT NULL, kind int NOT NULL, total int GENERATED ALWAYS AS (qty * price) STORED, third numeric(12,2) GENERATED ALWAYS AS (price / 3.0) VIRTUAL NOT NULL);
CREATE UNIQUE INDEX shop_code_low ON shop (lower(code));
CREATE UNIQUE INDEX shop_kind_once ON shop (price) WHERE kind > 0;
INSERT INTO shop (id, qty, price, code, kind) SELECT k, k, k * 100, 'C' || k, k % 2 FROM generate_series(1, 6) k;
CREATE TABLE meets (id int PRIMARY KEY, a numeric NOT NULL, b int NOT NULL, c text NOT NULL, g numeric GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
CREATE UNIQUE INDEX meets_c ON meets (upper(c));
CREATE TABLE flagged (id int PRIMARY KEY, code text, kind int);
CREATE UNIQUE INDEX flagged_code ON flagged (code) WHERE kind > 0;
INSERT INTO flagged VALUES (1, 'x', 1), (2, 'y', 0);
INSERT INTO meets (id, a, b, c) VALUES (1, 1, 1, 'x1'), (2, 2, 1, 'y2');
CREATE TABLE late (id int PRIMARY KEY, a numeric CONSTRAINT late_a UNIQUE DEFERRABLE);
INSERT INTO late VALUES (1, 1), (2, 2);
CREATE TABLE late_main (id int PRIMARY KEY, a numeric CONSTRAINT late_main_a UNIQUE DEFERRABLE);
INSERT INTO late_main VALUES (1, 1);
CREATE TABLE apart (id int PRIMARY KEY, a numeric, g numeric GENERATED ALWAYS AS (a * 2) STORED, CONSTRAINT apart_g EXCLUDE (g WITH =));
INSERT INTO apart (id, a) VALUES (1, 1), (2, 2);
CREATE TABLE made_key (a numeric, n text, id numeric GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY);
INSERT INTO made_key VALUES (1, 'a'), (2, 'b');
CREATE TABLE given_key (id numeric PRIMARY KEY, n text);
INSERT INTO given_key VALUES (1, 'a'), (2, 'b');
CREATE TABLE ratio (id int PRIMARY KEY, n int NOT NULL);
CREATE UNIQUE INDEX ratio_n ON ratio ((100 / n)) WHERE costly(n);
INSERT INTO ratio VALUES (1, 0), (2, 1), (3, 2);
CREATE TABLE pairs (id int PRIMARY KEY, a int, b int);
CREATE UNIQUE INDEX pairs_same ON pairs ((a = b), id);
INSERT INTO pairs VALUES (1, 1, 10), (2, 2, 20);
CREATE TABLE gone (id int PRIMARY KEY, code text);
CREATE UNIQUE INDEX gone_code ON gone (upper(code));
INSERT INTO gone VALUES (1, 'a1'), (2, 'b2');
SET ROLE rb_ac_owner;
CREATE FUNCTION norm(t text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE 'norm as %', current_user; RETURN lower(t); END $$;
CREATE TABLE normed (id int PRIMARY KEY, code text);
CREATE UNIQUE INDEX normed_code ON normed (norm(code));
INSERT INTO normed VALUES (1, 'A'), (2, NULL);
RESET ROLE;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'meets', 'late', 'late_main', 'apart', 'made_key', 'given_key', 'ratio', 'pairs', 'gone', 'normed', 'flagged']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (20, 2, 2050, 'f20', 1);
INSERT INTO meets (id, a, b, c) VALUES (3, 1.1, 0, 'x3');
INSERT INTO late VALUES (3, 1.1);
INSERT INTO apart (id, a) VALUES (3, 1.1);
INSERT INTO made_key VALUES (1.1, 'f');
INSERT INTO given_key VALUES (1.1, 'f');
INSERT INTO flagged VALUES (3, 'x', 0);
INSERT INTO normed VALUES (3, NULL);
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE shop SET price = 111 WHERE id = 1;
INSERT INTO late_main VALUES (2, 1.1);
UPDATE gone SET code = 'c3' WHERE id = 1;
SET rowbranch.branch = 'f';
UPDATE gone SET code = 'd4' WHERE id = 1;
\o
\c
ALTER TABLE shop ALTER COLUMN code TYPE varchar(20);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, price, code, kind) VALUES (7, 7, 7000, 'c1', 0);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 10010, 'c2', 0);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 10010, 'F20', 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, price, code, kind) VALUES (7, 7, 7000, 'F20', 0) RETURNING pg_typeof(code);
\c
ALTER TABLE shop ALTER COLUMN kind TYPE bigint;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 100, 'f21', 5000000000);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 2050, 'f21', 5000000000);
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (21, 1, 100, 'f21', 0) RETURNING pg_typeof(kind);
\c
ALTER TABLE shop ALTER COLUMN total TYPE bigint;
\c
SET rowbranch.branch = 'f';
SELECT total, pg_typeof(total) FROM shop WHERE id IN (1, 20) ORDER BY id;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET total = 1 WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET qty = 3 WHERE id = 20 RETURNING total, pg_typeof(total);
\c
ALTER TABLE shop ALTER COLUMN third TYPE numeric(12,5);
\c
SET rowbranch.branch = 'f';
SELECT third FROM shop WHERE id IN (1, 2) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT third FROM shop WHERE id = 1;
\c
ALTER TABLE shop ALTER COLUMN third TYPE text COLLATE "C";
\c
SET rowbranch.branch = 'f';
SELECT left(third, 9), pg_collation_for(third) FROM shop WHERE id = 1;
\c
SELECT string_agg(pk ->> 'id', ',' ORDER BY pk ->> 'id') FROM rowbranch.diff('f') WHERE tbl = 'shop'::regclass;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN total TYPE int USING 3;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN third TYPE int USING 3;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN total TYPE date;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN qty TYPE bigint;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN price TYPE bigint;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'meets'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SET rowbranch.branch = 'main';
ALTER TABLE meets ALTER COLUMN c TYPE varchar(1) USING left(c, 1);
\c
SET rowbranch.branch = 'main';
ALTER TABLE flagged ALTER COLUMN kind TYPE bigint USING kind + 1;
\c
SET rowbranch.branch = 'main';
ALTER TABLE meets ALTER COLUMN g TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE gone ALTER COLUMN code TYPE text USING CASE code WHEN 'a1' THEN 'b2' ELSE code END;
\c
SET rowbranch.branch = 'main';
ALTER TABLE late ALTER COLUMN a TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE late_main ALTER COLUMN a TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE apart ALTER COLUMN g TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE made_key ALTER COLUMN id TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE given_key ALTER COLUMN id TYPE int;
\c
SET rowbranch.branch = 'main';
ALTER TABLE made_key ALTER COLUMN id TYPE int USING 3;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'meets'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'late'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'apart'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'made_key'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'given_key'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key;
SELECT string_agg(c, ',' ORDER BY id) FROM meets;
\c
ALTER TABLE made_key ALTER COLUMN id TYPE numeric(10,1);
\c
SET rowbranch.branch = 'f';
INSERT INTO made_key VALUES (1, 'x');
\c
SET rowbranch.branch = 'f';
UPDATE made_key SET a = 7 WHERE id = 2 RETURNING id;
SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key;
\c
SET rowbranch.branch = 'main';
SET enable_indexscan = off;
SET enable_bitmapscan = off;
ALTER TABLE ratio ALTER COLUMN n TYPE smallint;
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'ratio'::regclass AND attnum > 0 AND NOT attisdropped;
\c
SET ROLE rb_ac_owner;
CREATE OR REPLACE FUNCTION norm(t text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN IF current_setting('rb_ac.ran_as', true) IS DISTINCT FROM current_user THEN PERFORM set_config('rb_ac.ran_as', current_user, false); RAISE NOTICE 'norm as %', current_user; END IF; RETURN lower(t); END $$;
RESET ROLE;
\set VERBOSITY default
ALTER TABLE normed ALTER COLUMN code TYPE varchar(9);
\set VERBOSITY sqlstate
\c
SELECT string_agg(attname || ':' || format_type(atttypid, atttypmod), ',' ORDER BY attnum) FROM pg_attribute WHERE attrelid = 'normed'::regclass AND attnum > 0 AND NOT attisdropped;
\c
ALTER TABLE pairs ALTER COLUMN a TYPE text USING b, ALTER COLUMN b TYPE text USING a, ADD COLUMN z int DEFAULT 1;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(concat_ws(':', a, b, z), ',' ORDER BY id) FROM pairs;
\c
ALTER TABLE pairs ALTER COLUMN a TYPE int USING b::int, ALTER COLUMN b TYPE int USING a::int;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(concat_ws(':', a, b, pg_typeof(a)), ',' ORDER BY id) FROM pairs;
\c
SET rowbranch.branch = 'f';
UPDATE gone SET code = 'c3' WHERE id = 1;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 7;
SELECT rowbranch.merge('f') > 0;
SELECT string_agg(concat_ws(':', id, code, kind, total), ',' ORDER BY id) FROM shop WHERE id > 6;
SELECT string_agg(id::text, ',' ORDER BY id) FROM made_key;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_alter_column;
DROP DATABASE rb_alter_column_index;
DROP OWNED BY rb_ac_reader, rb_ac_owner;
DROP ROLE rb_ac_reader, rb_ac_owner;
