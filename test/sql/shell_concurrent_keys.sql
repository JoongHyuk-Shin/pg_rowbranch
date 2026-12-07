\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch \; CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL) \;
       INSERT INTO items VALUES (1,'a'),(2,'b'),(3,'c') \; SELECT rowbranch.enable('items') \;
       CREATE TABLE coded (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int, val text) \;
       INSERT INTO coded (a, val) VALUES (1,'a'),(2,'b'),(3,'c') \; SELECT rowbranch.enable('coded') \;
       CREATE TABLE shop (id int PRIMARY KEY, code text UNIQUE, src text, label text GENERATED ALWAYS AS ('l' || src) STORED UNIQUE, note text) \;
       INSERT INTO shop (id, code, src, note) SELECT i, 'c' || i, i, 'p' FROM generate_series(1000, 2999) i \;
       CREATE TABLE kids (id bigint PRIMARY KEY, pid bigint REFERENCES shop, code text REFERENCES shop (code), label text REFERENCES shop (label)) \;
       CREATE TABLE stores (id int PRIMARY KEY, code text UNIQUE, note text) \;
       INSERT INTO stores SELECT i, 'c' || i FROM generate_series(1000, 2999) i \;
       CREATE FUNCTION stores_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.note = 'move' THEN NEW.code := 'm' || OLD.code; END IF; RETURN NEW; END $$ \;
       CREATE TRIGGER stores_move BEFORE UPDATE ON stores FOR EACH ROW EXECUTE FUNCTION stores_move() \;
       CREATE TABLE stock (id bigint PRIMARY KEY, code text REFERENCES stores (code)) \;
       CREATE TABLE late (id int PRIMARY KEY, pid int REFERENCES shop DEFERRABLE INITIALLY DEFERRED) \;
       INSERT INTO kids (id) SELECT generate_series(1000, 2999) \;
       CREATE TABLE rates (id numeric PRIMARY KEY) \; INSERT INTO rates SELECT generate_series(1000, 2999) \;
       CREATE TABLE quotes (id int PRIMARY KEY, rate numeric REFERENCES rates) \;
       CREATE TABLE depots (id int PRIMARY KEY) \; INSERT INTO depots SELECT generate_series(1000, 2999) \;
       CREATE TABLE orders (id int PRIMARY KEY, pid int REFERENCES depots, note text) \;
       INSERT INTO orders SELECT i, i, 'pre' FROM generate_series(1000, 2999) i \;
       CREATE TABLE carts (id int, pid int REFERENCES depots, note text, PRIMARY KEY (id, pid)) \;
       INSERT INTO carts SELECT i, i, 'pre' FROM generate_series(1000, 2999) i \;
       SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids', 'late', 'rates', 'quotes', 'depots', 'orders', 'carts', 'stores', 'stock']::regclass[]) t \;
       CREATE ROLE rb_clerk \; GRANT SELECT, INSERT, UPDATE, DELETE ON shop, kids TO rb_clerk \;
       CREATE ROLE rb_guest \; GRANT USAGE ON SCHEMA rowbranch TO rb_guest \; GRANT SELECT ON shop TO rb_guest \;
       SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['f', 'e', 'h', 'x']) b \;
       ALTER TABLE quotes ALTER COLUMN rate TYPE int;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch='f' \; DELETE FROM items WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
SET ROLE rb_guest \; SELECT rowbranch.hold_key((SELECT e.oid FROM pg_class e WHERE e.relname LIKE 'data\_%' AND e.relnatts = 8 LIMIT 1), 2, true, 1);
\c
SET client_min_messages = warning;
DROP TABLE items, coded, shop, kids, late, rates, depots, orders, carts, stores, stock, quotes;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION stores_move();
DROP OWNED BY rb_clerk, rb_guest;
DROP ROLE rb_clerk, rb_guest;
