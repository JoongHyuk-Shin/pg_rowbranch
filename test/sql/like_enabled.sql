\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE stock (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int NOT NULL DEFAULT 1 CHECK (qty >= 0), note text DEFAULT 'none', total int GENERATED ALWAYS AS (qty * 2) STORED);
CREATE INDEX stock_note_idx ON stock (note);
COMMENT ON COLUMN stock.sku IS 'stock unit';
INSERT INTO stock (id, sku) VALUES (1, 'a'), (2, 'b');
CREATE TABLE stock_m (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int NOT NULL DEFAULT 1 CHECK (qty >= 0), note text DEFAULT 'none', total int GENERATED ALWAYS AS (qty * 2) STORED);
CREATE INDEX stock_m_note_idx ON stock_m (note);
COMMENT ON COLUMN stock_m.sku IS 'stock unit';
INSERT INTO stock_m (id, sku) VALUES (1, 'a'), (2, 'b');
CREATE TABLE stock_f_plain (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int NOT NULL DEFAULT 1 CHECK (qty >= 0), note text DEFAULT 'none', total int GENERATED ALWAYS AS (qty * 2) STORED);
CREATE INDEX stock_f_plain_note_idx ON stock_f_plain (note);
COMMENT ON COLUMN stock_f_plain.sku IS 'stock unit';
INSERT INTO stock_f_plain (id, sku) VALUES (1, 'a'), (2, 'b');
CREATE TABLE stock_m_plain (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int NOT NULL DEFAULT 1 CHECK (qty >= 0), note text DEFAULT 'none', total int GENERATED ALWAYS AS (qty * 2) STORED);
CREATE INDEX stock_m_plain_note_idx ON stock_m_plain (note);
COMMENT ON COLUMN stock_m_plain.sku IS 'stock unit';
INSERT INTO stock_m_plain (id, sku) VALUES (1, 'a'), (2, 'b');
SELECT rowbranch.enable('stock');
SELECT rowbranch.enable('stock_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
ALTER TABLE stock_f_plain ADD COLUMN added int DEFAULT 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE stock ADD COLUMN added int DEFAULT 5;
\c
SET client_min_messages = warning;
ALTER TABLE stock_f_plain ADD CONSTRAINT stock_f_plain_added_check CHECK (added < 100);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE stock ADD CONSTRAINT stock_added_check CHECK (added < 100);
\c
SET client_min_messages = warning;
CREATE INDEX stock_f_plain_added_idx ON stock_f_plain (added);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE INDEX stock_added_idx ON stock (added);
\c
SET client_min_messages = warning;
ALTER TABLE stock_f_plain ALTER COLUMN note SET NOT NULL;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE stock ALTER COLUMN note SET NOT NULL;
\c
SET client_min_messages = warning;
CREATE TABLE stock_f_plain_like (LIKE stock_f_plain INCLUDING ALL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TABLE stock_like (LIKE stock INCLUDING ALL);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_f_plain_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_f_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_f_plain_like'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_like'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_f_plain', 'T') FROM pg_indexes WHERE tablename = 'stock_f_plain_like' ORDER BY 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(indexdef, 'stock', 'T') FROM pg_indexes WHERE tablename = 'stock_like' ORDER BY 1;
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku) VALUES (1, 'a') RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku) VALUES (1, 'a') RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku) VALUES (2, 'a');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku) VALUES (2, 'a');
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku, qty) VALUES (3, 'c', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku, qty) VALUES (3, 'c', -1);
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku, added) VALUES (4, 'd', 100);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku, added) VALUES (4, 'd', 100);
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku, note) VALUES (5, 'e', NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku, note) VALUES (5, 'e', NULL);
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_like (id, sku, total) VALUES (6, 'f', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_like (id, sku, total) VALUES (6, 'f', 1);
\c
SET client_min_messages = warning;
SELECT col_description('stock_f_plain_like'::regclass, 2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT col_description('stock_like'::regclass, 2);
\c
SET client_min_messages = warning;
CREATE TABLE stock_f_plain_bare (LIKE stock_f_plain);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TABLE stock_bare (LIKE stock);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_f_plain_bare'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_bare'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
INSERT INTO stock_f_plain_bare (id, sku) VALUES (1, 'a');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock_bare (id, sku) VALUES (1, 'a');
\c
SET client_min_messages = warning;
CREATE TABLE stock_f_plain_some (LIKE stock_f_plain INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TABLE stock_some (LIKE stock INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_f_plain_some'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_some'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_f_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_f_plain_some'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_some'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_f_plain', 'T') FROM pg_indexes WHERE tablename = 'stock_f_plain_some' ORDER BY 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(indexdef, 'stock', 'T') FROM pg_indexes WHERE tablename = 'stock_some' ORDER BY 1;
\c
SET client_min_messages = warning;
CREATE TEMP TABLE stock_f_plain_stage (LIKE stock_f_plain INCLUDING ALL);
INSERT INTO stock_f_plain_stage (id, sku) VALUES (1, 'a'), (1, 'b');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TEMP TABLE stock_stage (LIKE stock INCLUDING ALL);
INSERT INTO stock_stage (id, sku) VALUES (1, 'a'), (1, 'b');
\c
SET client_min_messages = warning;
CREATE TABLE stock_f_plain_more (LIKE stock_f_plain INCLUDING ALL, extra int CHECK (extra > 0));
INSERT INTO stock_f_plain_more (id, sku, extra) VALUES (1, 'a', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE TABLE stock_more (LIKE stock INCLUDING ALL, extra int CHECK (extra > 0));
INSERT INTO stock_more (id, sku, extra) VALUES (1, 'a', 0);
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_f_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_f_plain_more'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_more'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, note, total, added FROM stock_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, sku, qty, note, total, added FROM stock ORDER BY id;
\c
SET client_min_messages = warning;
ALTER TABLE stock_m_plain ADD COLUMN added int DEFAULT 5;
\c
SET client_min_messages = warning;
ALTER TABLE stock_m ADD COLUMN added int DEFAULT 5;
\c
SET client_min_messages = warning;
ALTER TABLE stock_m_plain ADD CONSTRAINT stock_m_plain_added_check CHECK (added < 100);
\c
SET client_min_messages = warning;
ALTER TABLE stock_m ADD CONSTRAINT stock_m_added_check CHECK (added < 100);
\c
SET client_min_messages = warning;
CREATE INDEX stock_m_plain_added_idx ON stock_m_plain (added);
\c
SET client_min_messages = warning;
CREATE INDEX stock_m_added_idx ON stock_m (added);
\c
SET client_min_messages = warning;
ALTER TABLE stock_m_plain ALTER COLUMN note SET NOT NULL;
\c
SET client_min_messages = warning;
ALTER TABLE stock_m ALTER COLUMN note SET NOT NULL;
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_plain_like (LIKE stock_m_plain INCLUDING ALL);
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_like (LIKE stock_m INCLUDING ALL);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_plain_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_like'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_plain_like'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_like'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_m_plain', 'T') FROM pg_indexes WHERE tablename = 'stock_m_plain_like' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_m', 'T') FROM pg_indexes WHERE tablename = 'stock_m_like' ORDER BY 1;
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku) VALUES (1, 'a') RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku) VALUES (1, 'a') RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku) VALUES (2, 'a');
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku) VALUES (2, 'a');
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku, qty) VALUES (3, 'c', -1);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku, qty) VALUES (3, 'c', -1);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku, added) VALUES (4, 'd', 100);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku, added) VALUES (4, 'd', 100);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku, note) VALUES (5, 'e', NULL);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku, note) VALUES (5, 'e', NULL);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_like (id, sku, total) VALUES (6, 'f', 1);
\c
SET client_min_messages = warning;
INSERT INTO stock_m_like (id, sku, total) VALUES (6, 'f', 1);
\c
SET client_min_messages = warning;
SELECT col_description('stock_m_plain_like'::regclass, 2);
\c
SET client_min_messages = warning;
SELECT col_description('stock_m_like'::regclass, 2);
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_plain_bare (LIKE stock_m_plain);
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_bare (LIKE stock_m);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_plain_bare'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_bare'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
INSERT INTO stock_m_plain_bare (id, sku) VALUES (1, 'a');
\c
SET client_min_messages = warning;
INSERT INTO stock_m_bare (id, sku) VALUES (1, 'a');
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_plain_some (LIKE stock_m_plain INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_some (LIKE stock_m INCLUDING DEFAULTS INCLUDING CONSTRAINTS INCLUDING INDEXES);
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_plain_some'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT attname, format_type(atttypid, atttypmod), attnotnull, attgenerated, pg_get_expr(d.adbin, d.adrelid) FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum WHERE a.attrelid = 'stock_m_some'::regclass AND a.attnum > 0 AND NOT a.attisdropped ORDER BY a.attnum;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_plain_some'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_some'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_m_plain', 'T') FROM pg_indexes WHERE tablename = 'stock_m_plain_some' ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT replace(indexdef, 'stock_m', 'T') FROM pg_indexes WHERE tablename = 'stock_m_some' ORDER BY 1;
\c
SET client_min_messages = warning;
CREATE TEMP TABLE stock_m_plain_stage (LIKE stock_m_plain INCLUDING ALL);
INSERT INTO stock_m_plain_stage (id, sku) VALUES (1, 'a'), (1, 'b');
\c
SET client_min_messages = warning;
CREATE TEMP TABLE stock_m_stage (LIKE stock_m INCLUDING ALL);
INSERT INTO stock_m_stage (id, sku) VALUES (1, 'a'), (1, 'b');
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_plain_more (LIKE stock_m_plain INCLUDING ALL, extra int CHECK (extra > 0));
INSERT INTO stock_m_plain_more (id, sku, extra) VALUES (1, 'a', 0);
\c
SET client_min_messages = warning;
CREATE TABLE stock_m_more (LIKE stock_m INCLUDING ALL, extra int CHECK (extra > 0));
INSERT INTO stock_m_more (id, sku, extra) VALUES (1, 'a', 0);
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m_plain', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_plain_more'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT CASE WHEN contype = 'n' THEN '' ELSE replace(conname, 'stock_m', 'T') END, contype, pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid = 'stock_m_more'::regclass ORDER BY 2, 3, 1;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, note, total, added FROM stock_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, sku, qty, note, total, added FROM stock_m ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE stock_f_plain, stock_m_plain, stock, stock_m, stock_f_plain_like, stock_like, stock_f_plain_bare, stock_bare, stock_f_plain_some, stock_some, stock_f_plain_more, stock_more, stock_m_plain_like, stock_m_like, stock_m_plain_bare, stock_m_bare, stock_m_plain_some, stock_m_some, stock_m_plain_more, stock_m_more;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
