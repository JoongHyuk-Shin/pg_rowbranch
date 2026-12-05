\set VERBOSITY sqlstate
SELECT current_user AS boot \gset
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop0 (id int CONSTRAINT shop0_k PRIMARY KEY, note text);
INSERT INTO shop0 VALUES (1, 'a');
CREATE TABLE twin0 (id int CONSTRAINT twin0_k PRIMARY KEY, note text);
INSERT INTO twin0 VALUES (1, 'a');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop0');
\o
\c
SET client_min_messages = warning;
\o /dev/null

\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('shop0');
\o
\c
SET client_min_messages = warning;
SELECT conname, contype::text, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'twin0'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT conname, contype::text, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'shop0'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT indexrelid::regclass::text FROM pg_index WHERE indrelid = 'twin0'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT indexrelid::regclass::text FROM pg_index WHERE indrelid = 'shop0'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop1 (id int PRIMARY KEY, note text DEFAULT 'x');
INSERT INTO shop1 VALUES (1);
CREATE TABLE twin1 (id int PRIMARY KEY, note text DEFAULT 'x');
INSERT INTO twin1 VALUES (1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop1 ALTER COLUMN note SET DEFAULT 'y';
ALTER TABLE twin1 ALTER COLUMN note SET DEFAULT 'y';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('shop1');
\o
\c
SET client_min_messages = warning;
INSERT INTO twin1 VALUES (2) RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop1 VALUES (2) RETURNING id, note;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin1 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM shop1 ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE shop2_reader;
CREATE TABLE shop2 (id int PRIMARY KEY, note text);
INSERT INTO shop2 VALUES (1, 'a');
GRANT SELECT (id) ON shop2 TO shop2_reader;
CREATE ROLE twin2_reader;
CREATE TABLE twin2 (id int PRIMARY KEY, note text);
INSERT INTO twin2 VALUES (1, 'a');
GRANT SELECT (id) ON twin2 TO twin2_reader;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop2');
\o
\c
SET client_min_messages = warning;
\o /dev/null

\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('shop2');
\o
\c
SET client_min_messages = warning;
SELECT relacl IS NULL FROM pg_class WHERE oid = 'twin2'::regclass;
\c
SET client_min_messages = warning;
SELECT relacl IS NULL FROM pg_class WHERE oid = 'shop2'::regclass;
\c
SET client_min_messages = warning;
SELECT attname, replace(attacl::text, '/' || :'boot', '/boot') AS attacl FROM pg_attribute WHERE attrelid = 'twin2'::regclass AND attacl IS NOT NULL ORDER BY attnum;
\c
SET client_min_messages = warning;
SELECT attname, replace(attacl::text, '/' || :'boot', '/boot') AS attacl FROM pg_attribute WHERE attrelid = 'shop2'::regclass AND attacl IS NOT NULL ORDER BY attnum;
\c
SET client_min_messages = warning;
SET ROLE twin2_reader; SELECT id FROM twin2;
\c
SET client_min_messages = warning;
SET ROLE shop2_reader; SELECT id FROM shop2;
\c
SET client_min_messages = warning;
SET ROLE twin2_reader; SELECT note FROM twin2;
\c
SET client_min_messages = warning;
SET ROLE shop2_reader; SELECT note FROM shop2;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop3 (id int PRIMARY KEY, u int, note text);
INSERT INTO shop3 VALUES (1, 1, 'a');
CREATE UNIQUE INDEX shop3_u ON shop3 (u) WHERE note <> 'x) WHERE ((NOT rb_dead) AND (y';
CREATE TABLE twin3 (id int PRIMARY KEY, u int, note text);
INSERT INTO twin3 VALUES (1, 1, 'a');
CREATE UNIQUE INDEX twin3_u ON twin3 (u) WHERE note <> 'x) WHERE ((NOT rb_dead) AND (y';
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop3');
\o
\c
SET client_min_messages = warning;
\o /dev/null

\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.disable('shop3');
\o
\c
SET client_min_messages = warning;
SELECT pg_get_indexdef(indexrelid) FROM pg_index WHERE indrelid = 'twin3'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pg_get_indexdef(indexrelid) FROM pg_index WHERE indrelid = 'shop3'::regclass ORDER BY 1;
\c
SET client_min_messages = warning;
INSERT INTO twin3 VALUES (2, 1, 'b');
\c
SET client_min_messages = warning;
INSERT INTO shop3 VALUES (2, 1, 'b');
\c
SET client_min_messages = warning;
SELECT id, u, note FROM twin3 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, u, note FROM shop3 ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop0, twin0, shop1, twin1, shop2, twin2, shop3, twin3;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY shop2_reader, twin2_reader;
DROP ROLE shop2_reader, twin2_reader;
