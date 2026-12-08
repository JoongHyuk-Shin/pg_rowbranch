\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, qty int);
INSERT INTO shop VALUES (1, 1), (2, 3), (3, 9);
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_grow() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.qty::text); IF NEW.qty < 5 THEN UPDATE shop SET qty = qty + 1 WHERE id = NEW.id; END IF; RETURN NULL; END $$;
CREATE TRIGGER shop_g AFTER INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_grow();
CREATE TABLE twin (id int PRIMARY KEY, qty int);
INSERT INTO twin VALUES (1, 1), (2, 3), (3, 9);
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_grow() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.qty::text); IF NEW.qty < 5 THEN UPDATE twin SET qty = qty + 1 WHERE id = NEW.id; END IF; RETURN NULL; END $$;
CREATE TRIGGER twin_g AFTER INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_grow();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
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
DELETE FROM twin_log; INSERT INTO twin (id, qty) VALUES (63, 3) RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; INSERT INTO shop (id, qty) VALUES (63, 3) RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin (id, qty) VALUES (1064, 2) RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; INSERT INTO shop (id, qty) VALUES (1064, 2) RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET qty = 2 WHERE id = 3 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; UPDATE shop SET qty = 2 WHERE id = 3 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; UPDATE twin SET qty = 2 WHERE id = 2 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; UPDATE shop SET qty = 2 WHERE id = 2 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
INSERT INTO twin (id, qty) VALUES (65, 1), (66, 4), (67, 8) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT line FROM twin_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
INSERT INTO shop (id, qty) VALUES (65, 1), (66, 4), (67, 8) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT line FROM shop_log ORDER BY line;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (1, 0) ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; INSERT INTO shop VALUES (1, 0) ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; INSERT INTO twin VALUES (1068, 4) ON CONFLICT (id) DO NOTHING RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log; INSERT INTO shop VALUES (1068, 4) ON CONFLICT (id) DO NOTHING RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_log; MERGE INTO twin m USING (VALUES (69, 3)) v(id, qty) ON m.id = v.id WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.qty) RETURNING m.id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
DELETE FROM shop_log; MERGE INTO shop m USING (VALUES (69, 3)) v(id, qty) ON m.id = v.id WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.qty) RETURNING m.id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
SELECT id, qty FROM twin WHERE id IN (1, 3, 63, 65, 66, 67, 69) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, qty FROM shop WHERE id IN (1, 3, 63, 65, 66, 67, 69) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, qty FROM twin WHERE id IN (2, 1064, 1068) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, qty FROM shop WHERE id IN (2, 1064, 1068) ORDER BY id;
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
DROP TABLE shop_log, twin, twin_log, shop;
DROP SEQUENCE IF EXISTS shop_log_seq_seq, twin_log_seq_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_grow(), twin_grow();
