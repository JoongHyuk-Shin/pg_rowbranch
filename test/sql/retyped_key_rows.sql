\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int REFERENCES shop, pcode int REFERENCES shop (code) DEFERRABLE INITIALLY DEFERRED, note text);
INSERT INTO shop_kids VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c');
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int REFERENCES twin, pcode int REFERENCES twin (code) DEFERRABLE INITIALLY DEFERRED, note text);
INSERT INTO twin_kids VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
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
ALTER TABLE twin_kids ALTER COLUMN pid TYPE int USING pid + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pid TYPE int USING pid + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ALTER COLUMN pid TYPE bigint USING pid + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pid TYPE bigint USING pid + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ALTER COLUMN pcode TYPE int USING pcode + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pcode TYPE int USING pcode + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN id TYPE int USING id + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN id TYPE int USING id + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE bigint USING code + 1000;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE bigint USING code + 1000;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = k.pid)), (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.code = k.pcode));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = k.pid)), (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.code = k.pcode));
\c
SET client_min_messages = warning;
SELECT id, pid, pcode FROM twin_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, pcode FROM shop_kids ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ALTER COLUMN pid TYPE int USING pid + 1;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pid TYPE int USING pid + 1;
\c
SET client_min_messages = warning;
SELECT id, pid, pcode FROM twin_kids ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, pid, pcode FROM shop_kids ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (40, 8, 70, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (40, 8, 70, 'f') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ALTER COLUMN pid TYPE int USING CASE WHEN pid = 8 THEN 1008 ELSE pid END;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pid TYPE int USING CASE WHEN pid = 8 THEN 1008 ELSE pid END;
\c
SET client_min_messages = warning;
ALTER TABLE twin_kids ALTER COLUMN pcode TYPE bigint USING pcode + 10;
\c
SET client_min_messages = warning;
ALTER TABLE shop_kids ALTER COLUMN pcode TYPE bigint USING pcode + 10;
\c
SET client_min_messages = warning;
SELECT id, pid, pcode FROM twin_kids WHERE id IN (10, 40) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, pid, pcode FROM shop_kids WHERE id IN (10, 40) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_name = 'twin_kids';
\c
SET client_min_messages = warning;
SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns WHERE table_name = 'shop_kids';
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 4;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 4;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = k.pid)), (SELECT count(*) FROM twin_kids k WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.code = k.pcode));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = k.pid)), (SELECT count(*) FROM shop_kids k WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.code = k.pcode));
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
SELECT to_jsonb(r) FROM twin_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_kids r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, shop, shop_kids;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
