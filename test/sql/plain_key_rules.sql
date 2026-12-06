\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE keeper;
CREATE ROLE guest;
GRANT CREATE, USAGE ON SCHEMA public TO keeper, guest;
CREATE COLLATION ci (provider = icu, locale = 'und-u-ks-level2', deterministic = false);
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag text NOT NULL UNIQUE, note text);
INSERT INTO shop SELECT k, k * 10, 't' || k, 'n' || k FROM generate_series(1, 5) k;
ALTER TABLE shop OWNER TO keeper;
GRANT SELECT, REFERENCES ON shop TO guest;
CREATE TABLE shop_notes (id int PRIMARY KEY, ref int REFERENCES shop (code), tag text, name text COLLATE ci, body text);
INSERT INTO shop_notes VALUES (1, 10, 't1', 'T1', 'a'), (2, 20, 't2', 't2', 'b');
ALTER TABLE shop_notes OWNER TO guest;
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, tag text NOT NULL UNIQUE, note text);
INSERT INTO twin SELECT k, k * 10, 't' || k, 'n' || k FROM generate_series(1, 5) k;
ALTER TABLE twin OWNER TO keeper;
GRANT SELECT, REFERENCES ON twin TO guest;
CREATE TABLE twin_notes (id int PRIMARY KEY, ref int REFERENCES twin (code), tag text, name text COLLATE ci, body text);
INSERT INTO twin_notes VALUES (1, 10, 't1', 'T1', 'a'), (2, 20, 't2', 't2', 'b');
ALTER TABLE twin_notes OWNER TO guest;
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
SET ROLE guest; ALTER TABLE twin_notes ADD CONSTRAINT twin_notes_name_fk FOREIGN KEY (name) REFERENCES twin (tag);
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ADD CONSTRAINT shop_notes_name_fk FOREIGN KEY (name) REFERENCES shop (tag);
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE twin_notes ADD CONSTRAINT twin_notes_tag_fk FOREIGN KEY (tag) REFERENCES twin (tag);
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ADD CONSTRAINT shop_notes_tag_fk FOREIGN KEY (tag) REFERENCES shop (tag);
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (3, 30, 'T3', 'x', 'c');
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO shop_notes VALUES (3, 30, 'T3', 'x', 'c');
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE twin_notes ALTER COLUMN tag TYPE text COLLATE ci;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ALTER COLUMN tag TYPE text COLLATE ci;
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (3, 30, 'T3', 'x', 'c');
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO shop_notes VALUES (3, 30, 'T3', 'x', 'c');
\c
SET client_min_messages = warning;
REVOKE REFERENCES ON twin FROM guest;
\c
SET client_min_messages = warning;
REVOKE REFERENCES ON shop FROM guest;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE twin_notes ALTER COLUMN ref TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ALTER COLUMN ref TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE twin_notes ALTER COLUMN tag TYPE varchar(20);
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ALTER COLUMN tag TYPE varchar(20);
\c
SET client_min_messages = warning;
SET ROLE guest; SELECT pg_typeof(ref), pg_typeof(tag) FROM twin_notes WHERE id = 1;
\c
SET client_min_messages = warning;
SET ROLE guest; SELECT pg_typeof(ref), pg_typeof(tag) FROM shop_notes WHERE id = 1;
\c
SET client_min_messages = warning;
GRANT REFERENCES ON twin TO guest;
\c
SET client_min_messages = warning;
GRANT REFERENCES ON shop TO guest;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE twin_notes ALTER COLUMN ref TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE guest; ALTER TABLE shop_notes ALTER COLUMN ref TYPE bigint;
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO twin_notes VALUES (4, 999, 't4', 'x', 'orphan');
\c
SET client_min_messages = warning;
SET ROLE guest; INSERT INTO shop_notes VALUES (4, 999, 't4', 'x', 'orphan');
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM twin WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; DELETE FROM shop WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET ROLE keeper; DELETE FROM twin WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET ROLE keeper; DELETE FROM shop WHERE id = 1;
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
DROP TABLE shop_notes, twin, twin_notes, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP COLLATION ci;
DROP OWNED BY keeper, guest;
DROP ROLE keeper, guest;
