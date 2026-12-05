\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION failure_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE code text; said text; in_schema text; in_table text; in_column text; by_constraint text;
BEGIN
  EXECUTE statement;
  RETURN 'no error';
EXCEPTION WHEN OTHERS THEN
  GET STACKED DIAGNOSTICS code = RETURNED_SQLSTATE, said = MESSAGE_TEXT, in_schema = SCHEMA_NAME, in_table = TABLE_NAME, in_column = COLUMN_NAME, by_constraint = CONSTRAINT_NAME;
  RETURN format('%s schema=%s table=%s column=%s constraint=%s message=%s', code, in_schema, in_table, in_column, by_constraint, said);
END $$;
CREATE TABLE shop (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int CHECK (qty >= 0), CONSTRAINT shop_sane CHECK (qty < 1000000));
CREATE TABLE shop_kid (id int PRIMARY KEY, parent int NOT NULL REFERENCES shop, note text);
INSERT INTO shop VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
INSERT INTO shop_kid VALUES (1, 1, 'k1');
CREATE TABLE shop_m (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int CHECK (qty >= 0), CONSTRAINT shop_m_sane CHECK (qty < 1000000));
CREATE TABLE shop_m_kid (id int PRIMARY KEY, parent int NOT NULL REFERENCES shop_m, note text);
INSERT INTO shop_m VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
INSERT INTO shop_m_kid VALUES (1, 1, 'k1');
CREATE TABLE shop_f_plain (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int CHECK (qty >= 0), CONSTRAINT shop_f_plain_sane CHECK (qty < 1000000));
CREATE TABLE shop_f_plain_kid (id int PRIMARY KEY, parent int NOT NULL REFERENCES shop_f_plain, note text);
INSERT INTO shop_f_plain VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
INSERT INTO shop_f_plain_kid VALUES (1, 1, 'k1');
CREATE TABLE shop_m_plain (id int PRIMARY KEY, sku text NOT NULL UNIQUE, qty int CHECK (qty >= 0), CONSTRAINT shop_m_plain_sane CHECK (qty < 1000000));
CREATE TABLE shop_m_plain_kid (id int PRIMARY KEY, parent int NOT NULL REFERENCES shop_m_plain, note text);
INSERT INTO shop_m_plain VALUES (1, 'a', 1), (2, 'b', 2), (3, 'c', 3);
INSERT INTO shop_m_plain_kid VALUES (1, 1, 'k1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kid');
SELECT rowbranch.enable('shop_m');
SELECT rowbranch.enable('shop_m_kid');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
UPDATE shop_f_plain SET qty = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET qty = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_f_plain VALUES (4, 'd', 4) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (4, 'd', 4) RETURNING id;
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (1, 'again', 1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (1, 'again', 1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (4, 'again', 1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (4, 'again', 1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (9, 'a', 1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (9, 'a', 1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (9, 'd', 1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (9, 'd', 1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET id = 2 WHERE id = 3$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET id = 2 WHERE id = 3$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET sku = 'a' WHERE id = 2$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET sku = 'a' WHERE id = 2$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain (id, sku) VALUES (10, 'j'), (10, 'k')$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop (id, sku) VALUES (10, 'j'), (10, 'k')$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (1, 'again', 1) ON CONFLICT (sku) DO NOTHING$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (1, 'again', 1) ON CONFLICT (sku) DO NOTHING$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (9, 'z', -1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (9, 'z', -1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET qty = 2000000 WHERE id = 2$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET qty = 2000000 WHERE id = 2$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (9, NULL, 1)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (9, NULL, 1)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET sku = NULL WHERE id = 2$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET sku = NULL WHERE id = 2$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain_kid VALUES (2, 777, 'x')$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop_kid VALUES (2, 777, 'x')$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain_kid SET parent = 777 WHERE id = 1$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop_kid SET parent = 777 WHERE id = 1$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain_kid VALUES (3, NULL, 'x')$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop_kid VALUES (3, NULL, 'x')$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$DELETE FROM shop_f_plain WHERE id = 1$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$DELETE FROM shop WHERE id = 1$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET id = 50 WHERE id = 1$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET id = 50 WHERE id = 1$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
CREATE UNIQUE INDEX shop_f_plain_qty_idx ON shop_f_plain (qty);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
CREATE UNIQUE INDEX shop_qty_idx ON shop (qty);
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_f_plain SET qty = 1 WHERE id = 2$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$UPDATE shop SET qty = 1 WHERE id = 2$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
ALTER TABLE shop_f_plain ADD CONSTRAINT shop_f_plain_qty_low CHECK (qty < 500);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
ALTER TABLE shop ADD CONSTRAINT shop_qty_low CHECK (qty < 500);
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_f_plain VALUES (9, 'z', 600)$q$), 'shop_f_plain', 'T');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(failure_of($q$INSERT INTO shop VALUES (9, 'z', 600)$q$), 'shop', 'T');
\c
SET client_min_messages = warning;
SELECT id, sku, qty FROM shop_f_plain ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, sku, qty FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, parent FROM shop_f_plain_kid ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, parent FROM shop_kid ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE shop_m_plain SET qty = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE shop_m SET qty = 30 WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_m_plain VALUES (4, 'd', 4) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop_m VALUES (4, 'd', 4) RETURNING id;
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (1, 'again', 1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (1, 'again', 1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (4, 'again', 1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (4, 'again', 1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (9, 'a', 1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (9, 'a', 1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (9, 'd', 1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (9, 'd', 1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET id = 2 WHERE id = 3$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET id = 2 WHERE id = 3$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET sku = 'a' WHERE id = 2$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET sku = 'a' WHERE id = 2$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain (id, sku) VALUES (10, 'j'), (10, 'k')$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m (id, sku) VALUES (10, 'j'), (10, 'k')$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (1, 'again', 1) ON CONFLICT (sku) DO NOTHING$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (1, 'again', 1) ON CONFLICT (sku) DO NOTHING$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (9, 'z', -1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (9, 'z', -1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET qty = 2000000 WHERE id = 2$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET qty = 2000000 WHERE id = 2$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (9, NULL, 1)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (9, NULL, 1)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET sku = NULL WHERE id = 2$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET sku = NULL WHERE id = 2$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain_kid VALUES (2, 777, 'x')$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_kid VALUES (2, 777, 'x')$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain_kid SET parent = 777 WHERE id = 1$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_kid SET parent = 777 WHERE id = 1$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain_kid VALUES (3, NULL, 'x')$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_kid VALUES (3, NULL, 'x')$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$DELETE FROM shop_m_plain WHERE id = 1$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$DELETE FROM shop_m WHERE id = 1$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET id = 50 WHERE id = 1$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET id = 50 WHERE id = 1$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
CREATE UNIQUE INDEX shop_m_plain_qty_idx ON shop_m_plain (qty);
\c
SET client_min_messages = warning;
CREATE UNIQUE INDEX shop_m_qty_idx ON shop_m (qty);
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m_plain SET qty = 1 WHERE id = 2$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$UPDATE shop_m SET qty = 1 WHERE id = 2$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
ALTER TABLE shop_m_plain ADD CONSTRAINT shop_m_plain_qty_low CHECK (qty < 500);
\c
SET client_min_messages = warning;
ALTER TABLE shop_m ADD CONSTRAINT shop_m_qty_low CHECK (qty < 500);
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m_plain VALUES (9, 'z', 600)$q$), 'shop_m_plain', 'T');
\c
SET client_min_messages = warning;
SELECT replace(failure_of($q$INSERT INTO shop_m VALUES (9, 'z', 600)$q$), 'shop_m', 'T');
\c
SET client_min_messages = warning;
SELECT id, sku, qty FROM shop_m_plain ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, sku, qty FROM shop_m ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, parent FROM shop_m_plain_kid ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, parent FROM shop_m_kid ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_f_plain, shop_f_plain_kid, shop_m_plain, shop_m_plain_kid, shop, shop_kid, shop_m, shop_m_kid;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION failure_of(text);
