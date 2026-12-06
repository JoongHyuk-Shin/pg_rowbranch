\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, qty int NOT NULL, price int NOT NULL, code text NOT NULL, kind int NOT NULL, total int GENERATED ALWAYS AS (qty * price) STORED);
CREATE UNIQUE INDEX shop_code_low ON shop (lower(code));
CREATE UNIQUE INDEX shop_kind_once ON shop (price) WHERE kind > 0;
INSERT INTO shop (id, qty, price, code, kind) SELECT k, k, k * 100, 'C' || k, k % 2 FROM generate_series(1, 6) k;
CREATE TABLE twin (id int PRIMARY KEY, qty int NOT NULL, price int NOT NULL, code text NOT NULL, kind int NOT NULL, total int GENERATED ALWAYS AS (qty * price) STORED);
CREATE UNIQUE INDEX twin_code_low ON twin (lower(code));
CREATE UNIQUE INDEX twin_kind_once ON twin (price) WHERE kind > 0;
INSERT INTO twin (id, qty, price, code, kind) SELECT k, k, k * 100, 'C' || k, k % 2 FROM generate_series(1, 6) k;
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
ALTER TABLE twin ALTER COLUMN code TYPE varchar(20);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE varchar(20);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (7, 7, 7000, 'c1', 0);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, qty, price, code, kind) VALUES (7, 7, 7000, 'c1', 0);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (1001, 1, 10010, 'c2', 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (1001, 1, 10010, 'c2', 0);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN kind TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN kind TYPE bigint;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 5000000000);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 5000000000);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 0) RETURNING pg_typeof(kind), pg_typeof(code);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 0) RETURNING pg_typeof(kind), pg_typeof(code);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN total TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN total TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN qty TYPE bigint;
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN qty TYPE bigint;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (8, 8, 800, 'c8', 0) RETURNING total, pg_typeof(total);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, qty, price, code, kind) VALUES (8, 8, 800, 'c8', 0) RETURNING total, pg_typeof(total);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (9, 9, 300, 'c9', 7);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, qty, price, code, kind) VALUES (9, 9, 300, 'c9', 7);
\c
SET client_min_messages = warning;
ALTER TABLE twin ALTER COLUMN code TYPE int USING length(code);
\c
SET client_min_messages = warning;
ALTER TABLE shop ALTER COLUMN code TYPE int USING length(code);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (9, 9, 900, 'C8', 0);
\c
SET client_min_messages = warning;
INSERT INTO shop (id, qty, price, code, kind) VALUES (9, 9, 900, 'C8', 0);
\c
SET client_min_messages = warning;
INSERT INTO twin (id, qty, price, code, kind) VALUES (9, 9, 900, 'c9', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, qty, price, code, kind) VALUES (9, 9, 900, 'c9', 0) RETURNING id;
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
