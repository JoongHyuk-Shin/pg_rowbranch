\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, qty int NOT NULL, note text);
INSERT INTO shop SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION shop_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF (SELECT sum(qty) FROM shop) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;
CREATE CONSTRAINT TRIGGER shop_total AFTER INSERT OR UPDATE ON shop DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION shop_total();
CREATE TABLE shop_late (id int PRIMARY KEY, qty int NOT NULL, note text);
INSERT INTO shop_late SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION shop_late_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF (SELECT sum(qty) FROM shop_late) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;
CREATE TABLE twin (id int PRIMARY KEY, qty int NOT NULL, note text);
INSERT INTO twin SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION twin_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF (SELECT sum(qty) FROM twin) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;
CREATE CONSTRAINT TRIGGER twin_total AFTER INSERT OR UPDATE ON twin DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION twin_total();
CREATE TABLE twin_late (id int PRIMARY KEY, qty int NOT NULL, note text);
INSERT INTO twin_late SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
CREATE FUNCTION twin_late_total() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF (SELECT sum(qty) FROM twin_late) > 100 THEN RAISE EXCEPTION 'total too high' USING ERRCODE = 'P0001'; END IF; RETURN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_late');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
CREATE CONSTRAINT TRIGGER twin_late_total AFTER INSERT OR UPDATE ON twin_late DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION twin_late_total();
\c
SET client_min_messages = warning;
CREATE CONSTRAINT TRIGGER shop_late_total AFTER INSERT OR UPDATE ON shop_late DEFERRABLE INITIALLY IMMEDIATE FOR EACH ROW EXECUTE FUNCTION shop_late_total();
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin VALUES (7, 200, 'big'); UPDATE twin SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM twin WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop VALUES (7, 200, 'big'); UPDATE shop SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM shop WHERE id = 7;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin VALUES (8, 200, 'big'); SELECT 'still open'; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop VALUES (8, 200, 'big'); SELECT 'still open'; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_total IMMEDIATE; INSERT INTO twin VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_total IMMEDIATE; INSERT INTO shop VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
INSERT INTO twin_late VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
INSERT INTO shop_late VALUES (8, 200, 'big');
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS twin_late_total DEFERRED; INSERT INTO twin_late VALUES (7, 200, 'big'); UPDATE twin_late SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM twin_late WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS shop_late_total DEFERRED; INSERT INTO shop_late VALUES (7, 200, 'big'); UPDATE shop_late SET qty = 1 WHERE id = 7; COMMIT; SELECT qty FROM shop_late WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin VALUES (9, 300, 'f'); UPDATE twin SET qty = 2 WHERE id = 9; COMMIT; SELECT qty FROM twin WHERE id = 9;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop VALUES (9, 300, 'f'); UPDATE shop SET qty = 2 WHERE id = 9; COMMIT; SELECT qty FROM shop WHERE id = 9;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (10, 500, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (10, 500, 'f');
\c
SET client_min_messages = warning;
INSERT INTO twin_late VALUES (10, 500, 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_late VALUES (10, 500, 'f');
\c
SET client_min_messages = warning;
INSERT INTO twin_late VALUES (11, 3, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_late VALUES (11, 3, 'f') RETURNING id;
\c
SET client_min_messages = warning;
DROP TRIGGER twin_late_total ON twin_late; INSERT INTO twin_late VALUES (12, 400, 'free') RETURNING id;
\c
SET client_min_messages = warning;
DROP TRIGGER shop_late_total ON shop_late; INSERT INTO shop_late VALUES (12, 400, 'free') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_late r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_late r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_late, shop, shop_late;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_total(), shop_late_total(), twin_total(), twin_late_total();
