\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_two_upserts;
CREATE DATABASE rb_two_upserts;
\c rb_two_upserts :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE tu_shop_p (pid int PRIMARY KEY) \;
INSERT INTO tu_shop_p VALUES (1), (2) \;
CREATE TABLE tu_shop (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES tu_shop_p) \;
INSERT INTO tu_shop VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2) \;
CREATE TABLE tu_shop_c (cid int PRIMARY KEY, ref int REFERENCES tu_shop) \;
INSERT INTO tu_shop_c VALUES (1, 4) \;
CREATE FUNCTION tu_shop_side(k int) RETURNS int LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_shop VALUES (k, k, 'side' || k, 1) ON CONFLICT (id) DO NOTHING; RETURN k + 1; END $$ \;
CREATE TABLE tu_shop_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_shop_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_shop_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_shop_r AFTER INSERT OR UPDATE OR DELETE ON tu_shop FOR EACH ROW EXECUTE FUNCTION tu_shop_row();
CREATE TABLE tu_main_p (pid int PRIMARY KEY) \;
INSERT INTO tu_main_p VALUES (1), (2) \;
CREATE TABLE tu_main (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES tu_main_p) \;
INSERT INTO tu_main VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2) \;
CREATE TABLE tu_main_c (cid int PRIMARY KEY, ref int REFERENCES tu_main) \;
INSERT INTO tu_main_c VALUES (1, 4) \;
CREATE FUNCTION tu_main_side(k int) RETURNS int LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_main VALUES (k, k, 'side' || k, 1) ON CONFLICT (id) DO NOTHING; RETURN k + 1; END $$ \;
CREATE TABLE tu_main_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_main_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_main_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_main_r AFTER INSERT OR UPDATE OR DELETE ON tu_main FOR EACH ROW EXECUTE FUNCTION tu_main_row();
CREATE TABLE tu_f_p (pid int PRIMARY KEY) \;
INSERT INTO tu_f_p VALUES (1), (2) \;
CREATE TABLE tu_f (id int PRIMARY KEY, code int, tag text UNIQUE, pid int REFERENCES tu_f_p) \;
INSERT INTO tu_f VALUES (1, 10, 'm1', 1), (2, 20, 'm2', 1), (3, 30, 'm3', 2), (4, 40, 'm4', 2), (5, 50, 'm5', 2) \;
CREATE TABLE tu_f_c (cid int PRIMARY KEY, ref int REFERENCES tu_f) \;
INSERT INTO tu_f_c VALUES (1, 4) \;
CREATE FUNCTION tu_f_side(k int) RETURNS int LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_f VALUES (k, k, 'side' || k, 1) ON CONFLICT (id) DO NOTHING; RETURN k + 1; END $$ \;
CREATE TABLE tu_f_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_f_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_f_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_f_r AFTER INSERT OR UPDATE OR DELETE ON tu_f FOR EACH ROW EXECUTE FUNCTION tu_f_row();
CREATE TABLE tu_both (id int PRIMARY KEY, code int, tag text UNIQUE) \;
INSERT INTO tu_both VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3') \;
CREATE TABLE tu_both_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_both_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_both_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_both_r AFTER INSERT OR UPDATE OR DELETE ON tu_both FOR EACH ROW EXECUTE FUNCTION tu_both_row() \;
CREATE FUNCTION tu_both_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_both_log (line) VALUES ('statement ' || TG_OP); RETURN NULL; END $$ \;
CREATE TRIGGER tu_both_s AFTER INSERT OR UPDATE OR DELETE ON tu_both FOR EACH STATEMENT EXECUTE FUNCTION tu_both_statement();
CREATE TABLE tu_bmain (id int PRIMARY KEY, code int, tag text UNIQUE) \;
INSERT INTO tu_bmain VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3') \;
CREATE TABLE tu_bmain_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_bmain_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_bmain_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_bmain_r AFTER INSERT OR UPDATE OR DELETE ON tu_bmain FOR EACH ROW EXECUTE FUNCTION tu_bmain_row() \;
CREATE FUNCTION tu_bmain_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_bmain_log (line) VALUES ('statement ' || TG_OP); RETURN NULL; END $$ \;
CREATE TRIGGER tu_bmain_s AFTER INSERT OR UPDATE OR DELETE ON tu_bmain FOR EACH STATEMENT EXECUTE FUNCTION tu_bmain_statement();
CREATE TABLE tu_bf (id int PRIMARY KEY, code int, tag text UNIQUE) \;
INSERT INTO tu_bf VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3') \;
CREATE TABLE tu_bf_log (seq serial PRIMARY KEY, line text) \;
CREATE FUNCTION tu_bf_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_bf_log (line) VALUES (TG_OP || ' ' || coalesce(NEW.id, OLD.id) || ' ' || coalesce(NEW.tag, OLD.tag)); RETURN NULL; END $$ \;
CREATE TRIGGER tu_bf_r AFTER INSERT OR UPDATE OR DELETE ON tu_bf FOR EACH ROW EXECUTE FUNCTION tu_bf_row() \;
CREATE FUNCTION tu_bf_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO tu_bf_log (line) VALUES ('statement ' || TG_OP); RETURN NULL; END $$ \;
CREATE TRIGGER tu_bf_s AFTER INSERT OR UPDATE OR DELETE ON tu_bf FOR EACH STATEMENT EXECUTE FUNCTION tu_bf_statement();
SELECT rowbranch.enable('tu_shop_p');
SELECT rowbranch.enable('tu_shop');
SELECT rowbranch.enable('tu_shop_c');
SELECT rowbranch.enable('tu_both');
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (100, 100, 'k1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (101, 101, 'k2', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (100, 100, 'k1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (101, 101, 'k2', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (102, 102, 'k3', 1) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id), b AS (INSERT INTO tu_shop VALUES (1, 11, 'k4', 1) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '!' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (102, 102, 'k3', 1) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id), b AS (INSERT INTO tu_main VALUES (1, 11, 'k4', 1) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag || '!' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (103, 103, 'same', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (104, 104, 'same', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (103, 103, 'same', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (104, 104, 'same', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (105, 105, 'k5', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (106, 106, 'm2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (105, 105, 'k5', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (106, 106, 'm2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (107, 107, 'k6', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id), c AS (INSERT INTO tu_shop VALUES (108, 108, 'k7', 2) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (107, 107, 'k6', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (1, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET code = tu_main.code + 1 RETURNING id), c AS (INSERT INTO tu_main VALUES (108, 108, 'k7', 2) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (109, 109, 'k8', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (110, 110, 'k9', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_shop VALUES (111, 111, 'k8', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (109, 109, 'k8', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (110, 110, 'k9', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_main VALUES (111, 111, 'k8', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (112, 112, 'k10', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (113, 113, 'k11', 9) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (112, 112, 'k10', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_main VALUES (113, 113, 'k11', 9) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (114, 114, 'n1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (SELECT id + 1 AS id FROM a)
  INSERT INTO tu_shop SELECT id, id, 'n2', 2 FROM b ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (114, 114, 'n1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (SELECT id + 1 AS id FROM a)
  INSERT INTO tu_main SELECT id, id, 'n2', 2 FROM b ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (116, 116, 'u1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) UPDATE tu_shop SET code = code + 100 WHERE id = 1 RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_main_log \; WITH a AS (INSERT INTO tu_main VALUES (116, 116, 'u1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) UPDATE tu_main SET code = code + 100 WHERE id = 1 RETURNING id \; SELECT line FROM tu_main_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1100, 100, 'f1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1101, 101, 'f2', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1100, 100, 'f1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1101, 101, 'f2', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1102, 102, 'm3', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1103, 103, 'z', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1102, 102, 'm3', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1103, 103, 'z', 2) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (2, 0, 'u1', 1) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id), b AS (INSERT INTO tu_shop VALUES (3, 0, 'u2', 2) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (2, 0, 'u1', 1) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 1 RETURNING id), b AS (INSERT INTO tu_f VALUES (3, 0, 'u2', 2) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1104, 104, 'f3', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (2, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id), c AS (INSERT INTO tu_shop VALUES (1105, 105, 'f4', 2) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1104, 104, 'f3', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (2, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 1 RETURNING id), c AS (INSERT INTO tu_f VALUES (1105, 105, 'f4', 2) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1106, 106, 'f5', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1107, 107, 'f6', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_shop VALUES (1108, 108, 'm5', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1106, 106, 'f5', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1107, 107, 'f6', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_f VALUES (1108, 108, 'm5', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1109, 109, 'f7', 1) ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_shop VALUES (1110, 110, 'f8', 2) ON CONFLICT (id) DO UPDATE SET code = excluded.code RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1109, 109, 'f7', 1) ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_f VALUES (1110, 110, 'f8', 2) ON CONFLICT (id) DO UPDATE SET code = excluded.code RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1111, 111, 'm4', 1) ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_shop VALUES (1112, 112, 'f9', 2) ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1111, 111, 'm4', 1) ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_f VALUES (1112, 112, 'f9', 2) ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1113, 113, 'p1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) INSERT INTO tu_shop VALUES (1114, 114, 'p2', 2) RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1113, 113, 'p1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) INSERT INTO tu_f VALUES (1114, 114, 'p2', 2) RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1115, 115, 'p3', 1) ON CONFLICT (id) DO NOTHING RETURNING id) INSERT INTO tu_shop VALUES (1116, 116, 'p3', 2) RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1115, 115, 'p3', 1) ON CONFLICT (id) DO NOTHING RETURNING id) INSERT INTO tu_f VALUES (1116, 116, 'p3', 2) RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1117, 117, 'm2', 1) RETURNING id)
  INSERT INTO tu_shop VALUES (1118, 118, 'p4', 1) ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1117, 117, 'm2', 1) RETURNING id)
  INSERT INTO tu_f VALUES (1118, 118, 'p4', 1) ON CONFLICT (id) DO NOTHING RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (3, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id) UPDATE tu_shop SET code = code + 100 WHERE id = 5 RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (3, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 1 RETURNING id) UPDATE tu_f SET code = code + 100 WHERE id = 5 RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1119, 119, 'd1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) DELETE FROM tu_shop WHERE id = 5 RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1119, 119, 'd1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) DELETE FROM tu_f WHERE id = 5 RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1120, 120, 'd2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) DELETE FROM tu_shop WHERE id = 4 RETURNING id \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1120, 120, 'd2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) DELETE FROM tu_f WHERE id = 4 RETURNING id \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1121, 121, 'k', 9) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1122, 122, 'k2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1121, 121, 'k', 9) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1122, 122, 'k2', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (4, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET pid = 9 RETURNING id), b AS (INSERT INTO tu_shop VALUES (1123, 123, 'k3', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (4, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET pid = 9 RETURNING id), b AS (INSERT INTO tu_f VALUES (1123, 123, 'k3', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1124, 124, 'f10', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (2, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET tag = 'm1' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1124, 124, 'f10', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (2, 0, 'x', 1) ON CONFLICT (id) DO UPDATE SET tag = 'm1' RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1125, 125, 'f11', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1126, tu_shop_side(1127), 'f12', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_shop VALUES (1129, 129, 'f13', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1125, 125, 'f11', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1126, tu_f_side(1127), 'f12', 1) ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_f VALUES (1129, 129, 'f13', 2) ON CONFLICT (id) DO NOTHING RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1131, 131, 'f14', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1132, 132, 'm1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT 1 \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1131, 131, 'f14', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1132, 132, 'm1', 1) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT 1 \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1133, 133, 'f15', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (1134, 134, 'f16', 1) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 1 RETURNING id) SELECT count(*) FROM a \; SELECT line FROM tu_shop_log ORDER BY line;
\c
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1133, 133, 'f15', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (1134, 134, 'f16', 1) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 1 RETURNING id) SELECT count(*) FROM a \; SELECT line FROM tu_f_log ORDER BY line;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE tu_shop SET code = code + 1 WHERE id = 4;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM tu_shop_log \; WITH a AS (INSERT INTO tu_shop VALUES (1130, 130, 'w1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_shop VALUES (4, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_shop.code + 10 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_shop_log ORDER BY line;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
BEGIN;
UPDATE tu_f SET code = code + 1 WHERE id = 4;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'main';
DELETE FROM tu_f_log \; WITH a AS (INSERT INTO tu_f VALUES (1130, 130, 'w1', 1) ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_f VALUES (4, 0, 'x', 2) ON CONFLICT (id) DO UPDATE SET code = tu_f.code + 10 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_f_log ORDER BY line;
\o
\c
SET rowbranch.branch = 'f';
SELECT id, code FROM tu_shop WHERE id IN (4, 1130) ORDER BY id;
\c
SELECT id, code FROM tu_f WHERE id IN (4, 1130) ORDER BY id;
\c
SET rowbranch.branch = 'main';
DELETE FROM tu_both_log \; WITH a AS (INSERT INTO tu_both VALUES (100, 100, 'k1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_both VALUES (101, 101, 'k2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_both_log ORDER BY line;
\c
DELETE FROM tu_bmain_log \; WITH a AS (INSERT INTO tu_bmain VALUES (100, 100, 'k1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_bmain VALUES (101, 101, 'k2') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_bmain_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_both_log \; WITH a AS (INSERT INTO tu_both VALUES (1100, 100, 'f1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_both VALUES (2, 0, 'x') ON CONFLICT (id) DO UPDATE SET code = tu_both.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_both_log ORDER BY line;
\c
DELETE FROM tu_bf_log \; WITH a AS (INSERT INTO tu_bf VALUES (1100, 100, 'f1') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_bf VALUES (2, 0, 'x') ON CONFLICT (id) DO UPDATE SET code = tu_bf.code + 1 RETURNING id) SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b) \; SELECT line FROM tu_bf_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_both_log \; WITH a AS (INSERT INTO tu_both VALUES (1101, 101, 'f2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_both VALUES (1102, 102, 'm3') ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_both VALUES (1103, 103, 'f3') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_both_log ORDER BY line;
\c
DELETE FROM tu_bf_log \; WITH a AS (INSERT INTO tu_bf VALUES (1101, 101, 'f2') ON CONFLICT (id) DO NOTHING RETURNING id), b AS (INSERT INTO tu_bf VALUES (1102, 102, 'm3') ON CONFLICT (id) DO NOTHING RETURNING id), c AS (INSERT INTO tu_bf VALUES (1103, 103, 'f3') ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id)
  SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b), (SELECT count(*) FROM c) \; SELECT line FROM tu_bf_log ORDER BY line;
\c
SET rowbranch.branch = 'f';
DELETE FROM tu_both_log \; WITH a AS (INSERT INTO tu_both VALUES (1104, 104, 'f4') ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_both VALUES (3, 0, 'x') ON CONFLICT (id) DO UPDATE SET code = tu_both.code + 1 RETURNING id \; SELECT line FROM tu_both_log ORDER BY line;
\c
DELETE FROM tu_bf_log \; WITH a AS (INSERT INTO tu_bf VALUES (1104, 104, 'f4') ON CONFLICT (id) DO NOTHING RETURNING id)
  INSERT INTO tu_bf VALUES (3, 0, 'x') ON CONFLICT (id) DO UPDATE SET code = tu_bf.code + 1 RETURNING id \; SELECT line FROM tu_bf_log ORDER BY line;
\c
SELECT id, code, tag, pid FROM tu_shop ORDER BY id;
\c
SELECT id, code, tag, pid FROM tu_main ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, code, tag, pid FROM tu_shop ORDER BY id;
\c
SELECT id, code, tag, pid FROM tu_f ORDER BY id;
\c
SELECT id, code, tag FROM tu_both ORDER BY id;
\c
SELECT id, code, tag FROM tu_bmain ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, code, tag FROM tu_both ORDER BY id;
\c
SELECT id, code, tag FROM tu_bf ORDER BY id;
\c
SELECT rowbranch.merge('f');
\c
SELECT id, code, tag, pid FROM tu_shop ORDER BY id;
\c
SELECT * FROM (SELECT id, code, tag, pid FROM tu_main WHERE id < 1000 AND id NOT IN (2, 3, 4, 5)
                         UNION ALL SELECT id, code, tag, pid FROM tu_f WHERE id >= 1000 OR id IN (2, 3, 4, 5)) s ORDER BY id;
\c
SELECT id, code, tag FROM tu_both ORDER BY id;
\c
SELECT * FROM (SELECT id, code, tag FROM tu_bmain WHERE id < 1000 AND id NOT IN (2, 3)
                         UNION ALL SELECT id, code, tag FROM tu_bf WHERE id >= 1000 OR id IN (2, 3)) s ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_two_upserts;
