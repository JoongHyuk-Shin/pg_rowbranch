\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int, tag text UNIQUE);
INSERT INTO shop VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3'), (4, 40, 'm4');
CREATE TABLE shop_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION shop_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO shop_log (line) VALUES ('after ' || TG_OP || ' ' || NEW.id::text || ' ' || NEW.tag); RETURN NULL; END $$;
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_after();
CREATE TABLE twin (id int PRIMARY KEY, code int, tag text UNIQUE);
INSERT INTO twin VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3'), (4, 40, 'm4');
CREATE TABLE twin_log (seq serial PRIMARY KEY, line text);
CREATE FUNCTION twin_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO twin_log (line) VALUES ('after ' || TG_OP || ' ' || NEW.id::text || ' ' || NEW.tag); RETURN NULL; END $$;
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_after();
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
SET session_replication_role = replica; DELETE FROM twin_log; INSERT INTO twin VALUES (9, 90, 'r9') RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; DELETE FROM shop_log; INSERT INTO shop VALUES (9, 90, 'r9') RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; DELETE FROM twin_log; INSERT INTO twin VALUES (1010, 100, 'r10') RETURNING id; SELECT line FROM twin_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET session_replication_role = replica; DELETE FROM shop_log; INSERT INTO shop VALUES (1010, 100, 'r10') RETURNING id; SELECT line FROM shop_log ORDER BY seq;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; UPDATE twin SET code = 21 WHERE id = 2 RETURNING id, code;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET session_replication_role = replica; UPDATE shop SET code = 21 WHERE id = 2 RETURNING id, code;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; DELETE FROM twin WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; DELETE FROM shop WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET session_replication_role = replica; INSERT INTO twin VALUES (11, 110, 'm1');
\c
SET client_min_messages = warning;
SET session_replication_role = replica; INSERT INTO shop VALUES (11, 110, 'm1');
\c
SET client_min_messages = warning;
SET session_replication_role = replica; INSERT INTO twin VALUES (1012, 120, 'm4');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET session_replication_role = replica; INSERT INTO shop VALUES (1012, 120, 'm4');
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM twin WHERE id IN (1, 3, 9, 11) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM shop WHERE id IN (1, 3, 9, 11) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, tag FROM twin WHERE id IN (2, 4, 1010, 1012) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, tag FROM shop WHERE id IN (2, 4, 1010, 1012) ORDER BY id;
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
DROP FUNCTION shop_after(), twin_after();
