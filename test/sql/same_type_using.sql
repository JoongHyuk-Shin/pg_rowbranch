\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO shop VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO twin VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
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
INSERT INTO twin VALUES (100, 1000, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (100, 1000, 'f') RETURNING id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE int USING CASE code WHEN 1000 THEN 10 ELSE code END;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE int USING CASE code WHEN 1000 THEN 10 ELSE code END;
\c
SET client_min_messages = warning;
SELECT id, code FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE int USING code + 1;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE int USING code + 1;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (101, 1001, 'dup');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (101, 1001, 'dup');
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE bigint USING CASE code WHEN 1001 THEN 11 ELSE code END;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE bigint USING CASE code WHEN 1001 THEN 11 ELSE code END;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE int USING CASE code WHEN 31 THEN 21 ELSE code END;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE int USING CASE code WHEN 31 THEN 21 ELSE code END;
\c
SET client_min_messages = warning;
SELECT id, code, pg_typeof(code) FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, pg_typeof(code) FROM shop ORDER BY id;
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
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
