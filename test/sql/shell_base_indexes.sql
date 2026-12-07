\set VERBOSITY sqlstate
SET client_min_messages = warning;
\set rows 'SELECT CASE WHEN i.indrelid = e.data_rel THEN ''data'' ELSE ''base'' END AS kind, CASE WHEN i.indisunique THEN ''unique '' ELSE '''' END || rowbranch.index_body(i.indexrelid) AS body FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid IN (e.data_rel, e.base_rel) AND NOT i.indisprimary WHERE e.user_rel = ''items''::regclass AND (i.indrelid = e.data_rel AND i.indisunique OR i.indrelid = e.base_rel)'
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, sku text NOT NULL UNIQUE, email text, slot int, gone boolean NOT NULL DEFAULT false, n int);
CREATE UNIQUE INDEX items_email ON items (lower(email)) NULLS NOT DISTINCT;
CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone;
CREATE INDEX items_n ON items (n);
INSERT INTO items SELECT k, 's' || k, 'E' || k || '@x', k, false, k FROM generate_series(1, 50) k;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT coalesce(string_agg(u.kind || ' ' || u.body, ' | ' ORDER BY u.kind, u.body), '-') FROM (:rows) u;
UPDATE items SET sku = 'moved' || id, email = 'M' || id || '@x', slot = slot + 1000 WHERE id <= 10;
\c
SET client_min_messages = warning;
SELECT base_rel::text AS base FROM rowbranch.enabled \gset
SELECT count(*) FROM :base;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, sku) VALUES (100, 's3');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, sku, email) VALUES (101, 'free1', 'e4@X');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, sku, slot) VALUES (102, 'free2', 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, sku, slot, gone, n) VALUES (103, 'free3', 5, true, 103) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (104, 'moved3', 'M3@x', 1003, false, 104) RETURNING id;
\c
SET client_min_messages = warning;
CREATE UNIQUE INDEX items_late ON items (n) INCLUDE (gone);
ALTER TABLE items ADD CONSTRAINT items_pair UNIQUE (slot, n);
ALTER TABLE items ADD COLUMN code int UNIQUE;
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE u.kind = 'base' AND u.body IN ('USING btree (rb_branch, n) INCLUDE (gone) WHERE (NOT rb_dead)', 'USING btree (rb_branch, slot, n) WHERE (NOT rb_dead)', 'USING btree (rb_branch, code) WHERE (NOT rb_dead)');
UPDATE items SET n = 5000 + id WHERE id = 20;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items (id, sku, n) VALUES (105, 'free5', 20);
\c
SET client_min_messages = warning;
ALTER TABLE items RENAME COLUMN sku TO label;
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE strpos(u.kind || ' ' || u.body, 'base USING btree (rb_branch, label) WHERE (NOT rb_dead)') > 0;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE items ALTER COLUMN code TYPE bigint;
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE strpos(u.kind || ' ' || u.body, 'base USING btree (rb_branch, code)') > 0;
DROP INDEX items_late;
ALTER TABLE items DROP CONSTRAINT items_pair;
ALTER TABLE items DROP COLUMN code;
ALTER TABLE items DROP COLUMN email;
\c
SET client_min_messages = warning;
SELECT coalesce(string_agg(u.kind || ' ' || u.body, ' | ' ORDER BY u.kind, u.body), '-') FROM (:rows) u;
\c
SET client_min_messages = warning;
BEGIN;
DROP INDEX items_slot;
ROLLBACK;
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE strpos(u.kind || ' ' || u.body, 'base USING btree (rb_branch, slot)') > 0;
\c
SET client_min_messages = warning;
DROP INDEX CONCURRENTLY items_slot;
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE strpos(u.kind || ' ' || u.body, 'rb_branch, slot') > 0;
CREATE UNIQUE INDEX items_slot ON items (slot) WHERE NOT gone;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.disable('items');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relname LIKE 'base\_%';
SELECT string_agg(indexrelid::regclass::text, ' ' ORDER BY 1) FROM pg_index WHERE indrelid = 'items'::regclass AND indisunique AND NOT indisprimary;
SELECT rowbranch.enable('items') \g /dev/null
\c
SET client_min_messages = warning;
SELECT count(*) FROM (:rows) u WHERE u.kind = 'base' AND starts_with(u.body, 'USING btree (rb_branch, ');
DROP TABLE items;
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_class WHERE relnamespace = 'rowbranch'::regnamespace AND relkind = 'i' AND relname LIKE 'base\_%';
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
