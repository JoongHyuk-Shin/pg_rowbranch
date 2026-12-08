\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION is_positive(v int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT v > 0';
CREATE FUNCTION is_small(v int) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN v < 1000; END $$;
CREATE FUNCTION keeper_only(v int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT v <> 13';
REVOKE EXECUTE ON FUNCTION keeper_only(int) FROM PUBLIC;
CREATE DOMAIN mail AS text CHECK (VALUE LIKE '%@%');
CREATE FUNCTION same_parity(a int, b int) RETURNS boolean LANGUAGE sql IMMUTABLE AS 'SELECT a % 2 = b % 2';
CREATE OPERATOR === (LEFTARG = int, RIGHTARG = int, FUNCTION = same_parity);
CREATE ROLE bob LOGIN;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE orders_on_main (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders_on_main TO bob;
INSERT INTO orders_on_main SELECT k, k * 10, 'u' || k || '@x', k * 2 FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE orders (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders TO bob;
INSERT INTO orders SELECT k, k * 10, 'u' || k || '@x', k * 2 FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('orders');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE orders_on_f (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders_on_f TO bob;
SET session_replication_role = replica;
INSERT INTO orders_on_f SELECT * FROM orders_on_main;
CREATE TABLE orders_on_base_of_f AS SELECT * FROM orders_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE orders_on_g (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders_on_g TO bob;
SET session_replication_role = replica;
INSERT INTO orders_on_g SELECT * FROM orders_on_main;
CREATE TABLE orders_on_base_of_g AS SELECT * FROM orders_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = 2000 WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = 2000 WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET qty = 15, n = 2 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET qty = 15, n = 2 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT qty_small CHECK (is_small(qty));
ALTER TABLE orders_on_f ADD CONSTRAINT qty_small CHECK (is_small(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT qty_small CHECK (is_small(qty));
\o
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = 70 WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = 70 WHERE id = 7 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT qty_small CHECK (is_small(qty));
ALTER TABLE orders_on_f ADD CONSTRAINT qty_small CHECK (is_small(qty));
ALTER TABLE orders_on_g ADD CONSTRAINT qty_small CHECK (is_small(qty));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT qty_small CHECK (is_small(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
ALTER TABLE orders_on_f ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
ALTER TABLE orders_on_g ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
ALTER TABLE orders_on_f ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
ALTER TABLE orders_on_g ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
ALTER TABLE orders_on_f ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
ALTER TABLE orders_on_g ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
ALTER TABLE orders_on_f ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
ALTER TABLE orders_on_g ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_f VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_g VALIDATE CONSTRAINT parity;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders VALIDATE CONSTRAINT parity;
\o
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET n = 3 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET n = 3 WHERE id = 6 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_f VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_g VALIDATE CONSTRAINT parity;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders VALIDATE CONSTRAINT parity;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main ADD CHECK (is_positive(n) AND is_small(qty));
ALTER TABLE orders_on_f ADD CHECK (is_positive(n) AND is_small(qty));
ALTER TABLE orders_on_g ADD CHECK (is_positive(n) AND is_small(qty));
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders ADD CHECK (is_positive(n) AND is_small(qty));
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE orders_on_k (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders_on_k TO bob;
ALTER TABLE orders_on_k ADD CONSTRAINT qty_small CHECK (is_small(qty));
ALTER TABLE orders_on_k ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
ALTER TABLE orders_on_k ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
ALTER TABLE orders_on_k ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
ALTER TABLE orders_on_k ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
ALTER TABLE orders_on_k VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_k ADD CHECK (is_positive(n) AND is_small(qty));
SET session_replication_role = replica;
INSERT INTO orders_on_k SELECT * FROM orders_on_f;
CREATE TABLE orders_on_base_of_k AS SELECT * FROM orders_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100, 6, 'new@x', 100) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100, 6, 'new@x', 100) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200, 6, 'new@x', 200) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200, 6, 'new@x', 200) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (100 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (100 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (200 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (200 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_main SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_main SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_main SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_main SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_main SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_main SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders_on_main SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_main SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_main VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_main VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110, 6, 'new@x', 110) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110, 6, 'new@x', 110) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210, 6, 'new@x', 210) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210, 6, 'new@x', 210) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (110 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (110 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (210 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (210 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_f SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_f SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_f SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_f SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_f VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120, 6, 'new@x', 120) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120, 6, 'new@x', 120) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220, 6, 'new@x', 220) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220, 6, 'new@x', 220) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (120 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (120 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (220 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (220 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_g SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_g SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_g SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders_on_g SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_g SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_g VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_g VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130, 6, 'new@x', 130) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130, 6, 'new@x', 130) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230, 6, 'new@x', 230) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230, 6, 'new@x', 230) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 0, 'zero@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 5000, 'big@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 5, 'no at sign', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 13, 'thirteen@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 6, 'odd@x', 3);
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (130 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (130 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (230 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (230 + 1, 6, 'null@x', NULL) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_k SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_k SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = -1 WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_k SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_k SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET email = 'gone' WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE orders_on_k SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_k SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET qty = qty + 2 WHERE id = 2 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders_on_k SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
UPDATE orders_on_k SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
UPDATE orders SET n = n + 1 WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = -5;
\c
SET client_min_messages = warning;
INSERT INTO orders_on_k VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_k VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (2, 7, 'up@x', 7) ON CONFLICT (id) DO UPDATE SET qty = EXCLUDED.qty + 2, n = 9 RETURNING qty;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_f b FULL JOIN orders_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_g b FULL JOIN orders_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_k b FULL JOIN orders_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main DROP CONSTRAINT not_thirteen;
ALTER TABLE orders_on_f DROP CONSTRAINT not_thirteen;
ALTER TABLE orders_on_g DROP CONSTRAINT not_thirteen;
ALTER TABLE orders_on_k DROP CONSTRAINT not_thirteen;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders DROP CONSTRAINT not_thirteen;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE orders_on_main DROP CONSTRAINT orders_on_main_check;
ALTER TABLE orders_on_f DROP CONSTRAINT orders_on_f_check;
ALTER TABLE orders_on_g DROP CONSTRAINT orders_on_g_check;
ALTER TABLE orders_on_k DROP CONSTRAINT orders_on_k_check;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE orders DROP CONSTRAINT orders_check;
\o
\c
SET client_min_messages = warning;
SET SESSION AUTHORIZATION bob;
INSERT INTO orders_on_f VALUES (300, 13, 'thirteen@x', 5001) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SET SESSION AUTHORIZATION bob;
INSERT INTO orders VALUES (300, 13, 'thirteen@x', 5001) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = 999 WHERE id = 300 RETURNING qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = 999 WHERE id = 300 RETURNING qty;
\c
SET client_min_messages = warning;
UPDATE orders_on_f SET qty = 1001 WHERE id = 300;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE orders SET qty = 1001 WHERE id = 300;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_f b FULL JOIN orders_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_g b FULL JOIN orders_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_k b FULL JOIN orders_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE orders_on_m (id int PRIMARY KEY, qty int NOT NULL, email text NOT NULL, n int);
GRANT SELECT, INSERT, UPDATE, DELETE ON orders_on_m TO bob;
ALTER TABLE orders_on_m ADD CONSTRAINT qty_small CHECK (is_small(qty));
ALTER TABLE orders_on_m ADD CONSTRAINT qty_positive CHECK (is_positive(qty));
ALTER TABLE orders_on_m ADD CONSTRAINT email_is_mail CHECK (email::mail IS NOT NULL);
ALTER TABLE orders_on_m ADD CONSTRAINT not_thirteen CHECK (keeper_only(qty));
ALTER TABLE orders_on_m ADD CONSTRAINT parity CHECK (qty === n) NOT VALID;
ALTER TABLE orders_on_m VALIDATE CONSTRAINT parity;
ALTER TABLE orders_on_m ADD CHECK (is_positive(n) AND is_small(qty));
ALTER TABLE orders_on_m DROP CONSTRAINT not_thirteen;
ALTER TABLE orders_on_m DROP CONSTRAINT orders_on_m_check;
SET session_replication_role = replica;
INSERT INTO orders_on_m SELECT * FROM orders_on_main;
CREATE TABLE orders_on_base_of_m AS SELECT * FROM orders_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE orders_on_m SET qty = qty + 2, n = n + 2 WHERE id IN (1, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE orders SET qty = qty + 2, n = n + 2 WHERE id IN (1, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO orders_on_m VALUES (400, 4, 'm@x', 4) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO orders VALUES (400, 4, 'm@x', 4) RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM orders_on_m WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM orders WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_m b FULL JOIN orders_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_orders AS SELECT coalesce(b.id, o.id) AS id FROM orders_on_m b FULL JOIN orders_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM orders_on_main WHERE id IN (SELECT id FROM moved_orders);
INSERT INTO orders_on_main SELECT * FROM orders_on_m WHERE id IN (SELECT id FROM moved_orders);
DELETE FROM orders_on_m;
DELETE FROM orders_on_base_of_m;
INSERT INTO orders_on_m SELECT * FROM orders_on_main;
INSERT INTO orders_on_base_of_m SELECT * FROM orders_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM orders_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM orders r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_f b FULL JOIN orders_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_g b FULL JOIN orders_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_k b FULL JOIN orders_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM orders_on_m b FULL JOIN orders_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'orders'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE orders_on_main, orders, orders_on_f, orders_on_base_of_f, orders_on_g, orders_on_base_of_g, orders_on_k, orders_on_base_of_k, orders_on_m, orders_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OPERATOR ===(integer,integer);
DROP FUNCTION is_positive(integer), is_small(integer), keeper_only(integer), same_parity(integer,integer);
DROP TYPE mail;
DROP OWNED BY bob;
DROP ROLE bob;
