\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_owner;
DROP ROLE IF EXISTS rb_owner_a;
DROP ROLE IF EXISTS rb_owner_b;
DROP ROLE IF EXISTS rb_owner_c;
CREATE DATABASE rb_owner;
CREATE ROLE rb_owner_b LOGIN;
CREATE ROLE rb_owner_a LOGIN IN ROLE rb_owner_b;
CREATE ROLE rb_owner_c LOGIN;
\c rb_owner :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
GRANT CREATE ON SCHEMA public TO rb_owner_a, rb_owner_b, rb_owner_c;
\o
\c rb_owner rb_owner_a
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, code text UNIQUE, n int, twice int GENERATED ALWAYS AS (n * 2) STORED);
INSERT INTO items (id, val, code, n) VALUES (1, 'a', 'c1', 1), (2, 'b', 'c2', 2);
CREATE VIEW before_vals AS SELECT id, val FROM items;
GRANT SELECT ON items, before_vals TO rb_owner_c;
CREATE TABLE authors (id int PRIMARY KEY, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text);
CREATE TABLE calc (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, a int);
INSERT INTO authors VALUES (1, 'ann');
INSERT INTO books VALUES (10, 1, 't');
INSERT INTO calc (a) VALUES (1);
CREATE TABLE shelves (id int, slot int, PRIMARY KEY (id, slot));
CREATE TABLE copies (id int PRIMARY KEY, shelf int, slot int, FOREIGN KEY (shelf, slot) REFERENCES shelves ON DELETE SET NULL (slot));
INSERT INTO shelves VALUES (1, 1);
INSERT INTO copies VALUES (1, 1, 1);
\o
\c rb_owner :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE towns (id int PRIMARY KEY);
INSERT INTO towns VALUES (1);
CREATE TABLE stores (id int PRIMARY KEY, code int UNIQUE, town_id int);
INSERT INTO stores VALUES (1, 10, 1);
CREATE TABLE notes (id int PRIMARY KEY, ref int REFERENCES stores (code));
INSERT INTO notes VALUES (1, 10);
CREATE TABLE memos (id int PRIMARY KEY, ref int);
CREATE TABLE memo_kids (FOREIGN KEY (ref) REFERENCES stores (code)) INHERITS (memos);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable(t) FROM unnest(ARRAY['items', 'authors', 'books', 'calc', 'shelves', 'copies', 'stores']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = 'items'::regclass;
\c rb_owner rb_owner_a
ALTER TABLE items ADD COLUMN extra text NOT NULL DEFAULT 'x';
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
SELECT string_agg(id || extra, ',' ORDER BY id) FROM items;
\c rb_owner rb_owner_a
ALTER TABLE items DROP COLUMN extra;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
SELECT count(*) FROM items;
\c
ALTER TABLE items ADD COLUMN c int CHECK (c > 0);
\c
SET rowbranch.branch = 'f';
UPDATE items SET c = -1 WHERE id = 1;
\c rb_owner rb_owner_a
ALTER TABLE items DROP COLUMN c;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
SELECT count(*) FROM items;
\c rb_owner rb_owner_a
ALTER TABLE items OWNER TO rb_owner_b;
\c rb_owner :"boot"
SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = 'items'::regclass;
\c rb_owner rb_owner_b
SET rowbranch.branch = 'main';
ALTER TABLE items OWNER TO rb_owner_c;
\c
SET rowbranch.branch = 'f';
UPDATE items SET val = 'B' WHERE id = 2 RETURNING val;
\c rb_owner rb_owner_c
SET rowbranch.branch = 'f';
SELECT string_agg(val, ',' ORDER BY id) FROM items;
SELECT string_agg(val, ',' ORDER BY id) FROM before_vals;
\c rb_owner rb_owner_b
SET rowbranch.branch = 'main';
ALTER TABLE items OWNER TO rb_owner_b, ENABLE ROW LEVEL SECURITY;
\c rb_owner :"boot"
REASSIGN OWNED BY rb_owner_a TO rb_owner_c;
\c
SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = 'books'::regclass;
\c
SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = 'calc'::regclass;
\c rb_owner rb_owner_c
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (2, 'bob');
INSERT INTO books VALUES (11, 2, 'u');
SELECT count(*) FROM books;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO body;
\c rb_owner rb_owner_b
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO rb_seq;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN rb_branch TO x;
\c
SET rowbranch.branch = 'main';
ALTER TABLE items RENAME COLUMN val TO code;
\c rb_owner rb_owner_c
ALTER TABLE books RENAME COLUMN author_id TO writer;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
INSERT INTO books (id, writer, title) VALUES (12, 99, 'x');
\c
SET rowbranch.branch = 'main';
UPDATE books SET writer = 1 WHERE id = 10 RETURNING writer;
\c rb_owner rb_owner_c
ALTER TABLE authors RENAME COLUMN id TO aid;
\c rb_owner :"boot"
SET rowbranch.branch = 'main';
DELETE FROM authors WHERE aid = 1;
\c
SET rowbranch.branch = 'f';
INSERT INTO books (id, writer, title) VALUES (12, 3, 'x');
\c
SET rowbranch.branch = 'main';
INSERT INTO books VALUES (12, 1, 'm') RETURNING writer;
\c
SET rowbranch.branch = 'main';
SELECT id FROM authors;
\c
ALTER TABLE copies RENAME COLUMN slot TO place;
\c
SET rowbranch.branch = 'main';
DELETE FROM shelves WHERE id = 1;
SELECT shelf, coalesce(place::text, '-') FROM copies;
\c
ALTER TABLE stores RENAME COLUMN code TO number;
\c
SET rowbranch.branch = 'main';
INSERT INTO notes VALUES (2, 99);
\c
SET rowbranch.branch = 'f';
DELETE FROM stores WHERE number = 10;
\c
SET rowbranch.branch = 'main';
SELECT code FROM stores;
\c
ALTER TABLE stores ADD CONSTRAINT stores_town_fk FOREIGN KEY (town_id) REFERENCES towns;
ALTER TABLE stores RENAME COLUMN town_id TO town;
\c
SET rowbranch.branch = 'f';
INSERT INTO stores VALUES (2, 20, 99);
\c
SET rowbranch.branch = 'main';
INSERT INTO stores VALUES (2, 20, 1) RETURNING town;
\c
SET rowbranch.branch = 'main';
DELETE FROM towns WHERE id = 1;
\c
ALTER TABLE notes RENAME COLUMN ref TO store_ref;
\c
SET rowbranch.branch = 'main';
INSERT INTO notes (id, store_ref) VALUES (3, 98);
\c
SET rowbranch.branch = 'main';
INSERT INTO notes (id, store_ref) VALUES (3, 10) RETURNING store_ref;
\c
SET rowbranch.branch = 'f';
DELETE FROM stores WHERE id = 1;
\c
ALTER TABLE memos RENAME COLUMN ref TO store_ref;
\c
SET rowbranch.branch = 'main';
INSERT INTO memo_kids (id, store_ref) VALUES (1, 97);
\c
SET rowbranch.branch = 'main';
INSERT INTO memo_kids (id, store_ref) VALUES (1, 10) RETURNING store_ref;
\c
BEGIN;
ALTER TABLE items OWNER TO rb_owner_c;
ALTER TABLE items RENAME COLUMN val TO txt;
ROLLBACK;
\c
SELECT string_agg(c.relowner::regrole::text, ',' ORDER BY k.o) FROM rowbranch.enabled e
                   CROSS JOIN LATERAL unnest(ARRAY[e.user_rel, e.data_rel, e.base_rel]) WITH ORDINALITY k(rel, o)
                   JOIN pg_class c ON c.oid = k.rel WHERE e.user_rel = 'items'::regclass;
\c rb_owner rb_owner_b
SET rowbranch.branch = 'f';
UPDATE items SET val = val || '!' WHERE id = 1 RETURNING val;
\c
ALTER TABLE items RENAME COLUMN val TO body;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
SELECT string_agg(body, ',' ORDER BY id) FROM items;
\c rb_owner rb_owner_c
SET rowbranch.branch = 'f';
SELECT string_agg(val, ',' ORDER BY id) FROM before_vals;
\c rb_owner rb_owner_b
ALTER TABLE items RENAME COLUMN id TO key;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
INSERT INTO items (key, body, code, n) VALUES (3, 'c', 'c3', 3);
INSERT INTO items (key, body) VALUES (3, 'C') ON CONFLICT (key) DO UPDATE SET body = EXCLUDED.body RETURNING key, body;
\c
SET rowbranch.branch = 'f';
INSERT INTO items (key, body) VALUES (1, 'dup');
\c rb_owner rb_owner_b
ALTER TABLE items RENAME COLUMN code TO tag;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
INSERT INTO items (key, body, tag) VALUES (4, 'd', 'c1');
\c rb_owner rb_owner_b
ALTER TABLE items RENAME COLUMN n TO amount;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
UPDATE items SET amount = 10 WHERE key = 3 RETURNING twice;
\c rb_owner rb_owner_c
ALTER TABLE calc RENAME COLUMN id TO cid;
\c rb_owner :"boot"
SET rowbranch.branch = 'f';
INSERT INTO calc (cid, a) VALUES (99, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (a) VALUES (2) RETURNING cid > 1;
\c
SELECT string_agg(pk::text || ' ' || op || ' ' || coalesce(new_row::text, '-'), '; ' ORDER BY pk::text) FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass;
\c
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT string_agg(key || body || twice, ',' ORDER BY key) FROM items;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c rb_owner rb_owner_b
SET rowbranch.branch = 'g';
UPDATE items SET body = 'G' WHERE key = 3;
\c rb_owner :"boot"
SELECT pk::text, new_row ->> 'body' FROM rowbranch.diff('g');
\c
SET rowbranch.branch = 'main';
UPDATE items SET body = 'M' WHERE key = 3;
\c
SELECT pk::text, branch_row ->> 'body', parent_row ->> 'body', (branch_row ? 'val')::text FROM rowbranch.conflicts('g');
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('g');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_owner;
DROP OWNED BY rb_owner_b, rb_owner_a, rb_owner_c;
DROP ROLE rb_owner_b, rb_owner_a, rb_owner_c;
