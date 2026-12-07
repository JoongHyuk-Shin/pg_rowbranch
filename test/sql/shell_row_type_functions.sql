\set VERBOSITY sqlstate
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text, extra int);
INSERT INTO shop VALUES (1, 10, 'a', 1), (2, 20, 'b', 2);
CREATE FUNCTION shop_all() RETURNS SETOF shop LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM shop ORDER BY id; END $$;
CREATE FUNCTION shop_label(r shop) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;
CREATE FUNCTION shop_labels(r shop[]) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(x.note, ',') FROM unnest(r) x $$;
CREATE FUNCTION shop_eq(a shop, b shop) RETURNS boolean LANGUAGE sql AS $$ SELECT a.id = b.id $$;
CREATE OPERATOR === (LEFTARG = shop, RIGHTARG = shop, FUNCTION = shop_eq);
CREATE FUNCTION shop_text(r shop) RETURNS text LANGUAGE sql AS $$ SELECT 'row ' || r.id $$;
CREATE CAST (shop AS text) WITH FUNCTION shop_text(shop);
CREATE FUNCTION shop_acc(s text, r shop) RETURNS text LANGUAGE sql AS $$ SELECT coalesce(s || '+', '') || r.note $$;
CREATE AGGREGATE shop_notes(shop) (SFUNC = shop_acc, STYPE = text);
CREATE DOMAIN shop_d AS shop;
CREATE FUNCTION shop_dom(r shop_d) RETURNS int LANGUAGE sql AS $$ SELECT (r).code $$;
CREATE TYPE shop_pair AS (s shop, n int);
CREATE FUNCTION shop_pair_of(r shop) RETURNS shop_pair LANGUAGE sql AS $$ SELECT ROW(r, 7)::shop_pair $$;
CREATE PROCEDURE shop_proc(r shop, INOUT t text) LANGUAGE plpgsql AS $$ BEGIN t := r.note; END $$;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text, extra int);
INSERT INTO twin VALUES (1, 10, 'a', 1), (2, 20, 'b', 2);
CREATE FUNCTION twin_all() RETURNS SETOF twin LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM twin ORDER BY id; END $$;
CREATE FUNCTION twin_label(r twin) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;
CREATE FUNCTION twin_labels(r twin[]) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(x.note, ',') FROM unnest(r) x $$;
CREATE FUNCTION twin_eq(a twin, b twin) RETURNS boolean LANGUAGE sql AS $$ SELECT a.id = b.id $$;
CREATE OPERATOR === (LEFTARG = twin, RIGHTARG = twin, FUNCTION = twin_eq);
CREATE FUNCTION twin_text(r twin) RETURNS text LANGUAGE sql AS $$ SELECT 'row ' || r.id $$;
CREATE CAST (twin AS text) WITH FUNCTION twin_text(twin);
CREATE FUNCTION twin_acc(s text, r twin) RETURNS text LANGUAGE sql AS $$ SELECT coalesce(s || '+', '') || r.note $$;
CREATE AGGREGATE twin_notes(twin) (SFUNC = twin_acc, STYPE = text);
CREATE DOMAIN twin_d AS twin;
CREATE FUNCTION twin_dom(r twin_d) RETURNS int LANGUAGE sql AS $$ SELECT (r).code $$;
CREATE TYPE twin_pair AS (s twin, n int);
CREATE FUNCTION twin_pair_of(r twin) RETURNS twin_pair LANGUAGE sql AS $$ SELECT ROW(r, 7)::twin_pair $$;
CREATE PROCEDURE twin_proc(r twin, INOUT t text) LANGUAGE plpgsql AS $$ BEGIN t := r.note; END $$;
SELECT rowbranch.enable('shop');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (3, 30, 'c', 3);
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, 30, 'c', 3);
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'f';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f') \g /dev/null
\c
SET client_min_messages = warning;
SELECT regexp_replace(string_agg(format('%s %s %s %s', t.oid::regtype, t.typrelid::regclass, a.typname, a.typnamespace::regnamespace), ' | ' ORDER BY t.typnamespace::regnamespace::text), 'data_[0-9]*', 'data_N', 'g') FROM pg_type t JOIN pg_type a ON a.oid = t.typarray WHERE t.typrelid IN ('shop'::regclass, (SELECT e.data_rel FROM rowbranch.enabled e WHERE e.user_rel = 'shop'::regclass));
\c
SET client_min_messages = warning;
ALTER TABLE shop ADD COLUMN later int DEFAULT 5;
ALTER TABLE twin ADD COLUMN later int DEFAULT 5;
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
ALTER TABLE shop DROP COLUMN extra;
ALTER TABLE twin DROP COLUMN extra;
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE bigint;
ALTER TABLE twin ALTER COLUMN code TYPE bigint;
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.disable('shop');
\o
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_type WHERE typname LIKE 'rowbranch\_swap\_%' OR typname LIKE '%disabled%';
\c
SET client_min_messages = warning;
SELECT typrelid::regclass FROM pg_type WHERE oid = 'shop'::regtype;
\c
SET client_min_messages = warning;
SELECT rowbranch.enable('shop') \g /dev/null
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SET rowbranch.branch = 'main';
SELECT shop_label(s), shop_labels(ARRAY[s]), s === s, s::text, shop_dom(s::shop_d), ((shop_pair_of(s)).s).note FROM shop s ORDER BY id;
SELECT shop_notes(s ORDER BY id) FROM shop s;
SELECT id, note FROM shop_all();
DO $$ DECLARE r shop; t text; BEGIN SELECT * INTO r FROM shop WHERE id = 2; CALL shop_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\c
SET client_min_messages = warning;
\pset tuples_only on
\pset format unaligned
SELECT twin_label(s), twin_labels(ARRAY[s]), s === s, s::text, twin_dom(s::twin_d), ((twin_pair_of(s)).s).note FROM twin s ORDER BY id;
SELECT twin_notes(s ORDER BY id) FROM twin s;
SELECT id, note FROM twin_all();
DO $$ DECLARE r twin; t text; BEGIN SELECT * INTO r FROM twin WHERE id = 2; CALL twin_proc(r, t); PERFORM set_config('rb.proc', t, false); END $$;
SELECT current_setting('rb.proc');
\pset tuples_only off
\pset format aligned
\c
SET client_min_messages = warning;
CREATE TABLE kept (id int PRIMARY KEY, note text);
CREATE TABLE kept_arrays (k int, p kept[]);
CREATE TABLE nested (id int PRIMARY KEY, note text);
CREATE DOMAIN nested_d AS nested;
CREATE TYPE nested_c AS (x nested_d);
CREATE TABLE nested_keeper (k int, c nested_c);
\c
SET client_min_messages = warning;
SELECT rowbranch.enable('kept');
\c
SET client_min_messages = warning;
\set VERBOSITY terse
DO $$ BEGIN PERFORM rowbranch.enable('kept'); EXCEPTION WHEN OTHERS THEN RAISE WARNING '%', substring(SQLERRM from 'row type of table [a-z_.]* is stored in column [a-z_.]*'); END $$;
\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
SELECT rowbranch.enable('nested');
\c
SET client_min_messages = warning;
SELECT string_agg(relkind::text, ',' ORDER BY relname) FROM pg_class WHERE relname IN ('kept', 'nested');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
CREATE TABLE later (id int PRIMARY KEY, a int, b int);
INSERT INTO later VALUES (1, 1, 1);
SELECT rowbranch.enable('later') \g /dev/null
CREATE TABLE later_keeper (k int, s later);
INSERT INTO later_keeper SELECT id, l FROM later l;
\c
SET client_min_messages = warning;
ALTER TABLE later DROP COLUMN b;
\c
SET client_min_messages = warning;
SELECT rowbranch.disable('later');
\c
SET client_min_messages = warning;
DROP TABLE later_keeper;
ALTER TABLE later DROP COLUMN b;
SELECT rowbranch.disable('later') \g /dev/null
\c
SET client_min_messages = warning;
SELECT l FROM later l;
\c
SET client_min_messages = warning;
SELECT rowbranch.disable('shop') \g /dev/null
DROP TABLE shop, twin CASCADE;
DROP TYPE shop_pair, twin_pair;
DROP TABLE kept_arrays, kept, nested_keeper, later;
DROP TYPE nested_c;
DROP DOMAIN nested_d;
DROP TABLE nested;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
