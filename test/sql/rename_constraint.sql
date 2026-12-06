\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION refused_by(statement text) RETURNS text LANGUAGE plpgsql AS $$ DECLARE name text; BEGIN EXECUTE statement; RETURN 'accepted'; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS name = CONSTRAINT_NAME; RETURN SQLSTATE || ' ' || name; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock_on_main (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
INSERT INTO stock_on_main SELECT k, 'c' || k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE stock (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
INSERT INTO stock SELECT k, 'c' || k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('stock');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock_on_f (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
SET session_replication_role = replica;
INSERT INTO stock_on_f SELECT * FROM stock_on_main;
CREATE TABLE stock_on_base_of_f AS SELECT * FROM stock_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock_on_g (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
SET session_replication_role = replica;
INSERT INTO stock_on_g SELECT * FROM stock_on_main;
CREATE TABLE stock_on_base_of_g AS SELECT * FROM stock_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE stock_on_f SET qty = 20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE stock SET qty = 20 WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT qty_pos TO qty_positive;
ALTER TABLE stock_on_f RENAME CONSTRAINT qty_pos TO qty_positive;
ALTER TABLE stock_on_g RENAME CONSTRAINT qty_pos TO qty_positive;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT qty_pos TO qty_positive;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT qty_pos TO other;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT qty_pos TO other;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT stock_on_main_code_key TO stock_on_main_code_uniq;
ALTER TABLE stock_on_f RENAME CONSTRAINT stock_on_f_code_key TO stock_on_f_code_uniq;
ALTER TABLE stock_on_g RENAME CONSTRAINT stock_on_g_code_key TO stock_on_g_code_uniq;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT stock_code_key TO stock_code_uniq;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT stock_on_main_pkey TO stock_on_main_pk;
ALTER TABLE stock_on_f RENAME CONSTRAINT stock_on_f_pkey TO stock_on_f_pk;
ALTER TABLE stock_on_g RENAME CONSTRAINT stock_on_g_pkey TO stock_on_g_pk;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT stock_pkey TO stock_pk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT qty_positive TO stock_on_main_pk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT qty_positive TO stock_pk;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main ADD CONSTRAINT qty_pos CHECK (qty < 1000);
ALTER TABLE stock_on_f ADD CONSTRAINT qty_pos CHECK (qty < 1000);
ALTER TABLE stock_on_g ADD CONSTRAINT qty_pos CHECK (qty < 1000);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock ADD CONSTRAINT qty_pos CHECK (qty < 1000);
\o
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_main VALUES (10, 'c1', 1)$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock VALUES (10, 'c1', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_main VALUES (10, 'n10', 0)$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock VALUES (10, 'n10', 0)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_main VALUES (1, 'n10', 1)$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock VALUES (1, 'n10', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_main VALUES (10, 'n10', 5000)$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock VALUES (10, 'n10', 5000)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$UPDATE stock_on_main SET code = 'c3' WHERE id = 4$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$UPDATE stock SET code = 'c3' WHERE id = 4$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_main VALUES (10, 'n10', 7)$q$), 'stock_on_main', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock VALUES (10, 'n10', 7)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
INSERT INTO stock_on_main VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_on_main_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
INSERT INTO stock VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_main VALUES (11, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_on_main_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock VALUES (11, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_main VALUES (12, 'm10', 5) ON CONFLICT ON CONSTRAINT stock_on_main_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO stock VALUES (12, 'm10', 5) ON CONFLICT ON CONSTRAINT stock_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_main VALUES (13, 'm10', 5) ON CONFLICT ON CONSTRAINT stock_on_main_pkey DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO stock VALUES (13, 'm10', 5) ON CONFLICT ON CONSTRAINT stock_pkey DO NOTHING;
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_f VALUES (20, 'c1', 1)$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (20, 'c1', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_f VALUES (20, 'n20', 0)$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (20, 'n20', 0)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_f VALUES (1, 'n20', 1)$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (1, 'n20', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_f VALUES (20, 'n20', 5000)$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (20, 'n20', 5000)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$UPDATE stock_on_f SET code = 'c3' WHERE id = 4$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$UPDATE stock SET code = 'c3' WHERE id = 4$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_f VALUES (20, 'n20', 7)$q$), 'stock_on_f', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (20, 'n20', 7)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
INSERT INTO stock_on_f VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_on_f_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_f VALUES (21, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_on_f_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock VALUES (21, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_f VALUES (22, 'm20', 5) ON CONFLICT ON CONSTRAINT stock_on_f_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock VALUES (22, 'm20', 5) ON CONFLICT ON CONSTRAINT stock_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_f VALUES (23, 'm20', 5) ON CONFLICT ON CONSTRAINT stock_on_f_pkey DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock VALUES (23, 'm20', 5) ON CONFLICT ON CONSTRAINT stock_pkey DO NOTHING;
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (30, 'c1', 1)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (30, 'c1', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (30, 'n30', 0)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (30, 'n30', 0)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (1, 'n30', 1)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (1, 'n30', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (30, 'n30', 5000)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (30, 'n30', 5000)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$UPDATE stock_on_g SET code = 'c3' WHERE id = 4$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$UPDATE stock SET code = 'c3' WHERE id = 4$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (30, 'n30', 7)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (30, 'n30', 7)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
INSERT INTO stock_on_g VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_on_g_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO stock VALUES (1, 'x', 5) ON CONFLICT ON CONSTRAINT stock_pk DO UPDATE SET qty = EXCLUDED.qty RETURNING id, qty;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_g VALUES (31, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_on_g_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO stock VALUES (31, 'c2', 5) ON CONFLICT ON CONSTRAINT stock_code_uniq DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_g VALUES (32, 'm30', 5) ON CONFLICT ON CONSTRAINT stock_on_g_code_key DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO stock VALUES (32, 'm30', 5) ON CONFLICT ON CONSTRAINT stock_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_g VALUES (33, 'm30', 5) ON CONFLICT ON CONSTRAINT stock_on_g_pkey DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO stock VALUES (33, 'm30', 5) ON CONFLICT ON CONSTRAINT stock_pkey DO NOTHING;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_f b FULL JOIN stock_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_g b FULL JOIN stock_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock_on_k (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
ALTER TABLE stock_on_k RENAME CONSTRAINT qty_pos TO qty_positive;
ALTER TABLE stock_on_k RENAME CONSTRAINT stock_on_k_code_key TO stock_on_k_code_uniq;
ALTER TABLE stock_on_k RENAME CONSTRAINT stock_on_k_pkey TO stock_on_k_pk;
ALTER TABLE stock_on_k ADD CONSTRAINT qty_pos CHECK (qty < 1000);
SET session_replication_role = replica;
INSERT INTO stock_on_k SELECT * FROM stock_on_f;
CREATE TABLE stock_on_base_of_k AS SELECT * FROM stock_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_k VALUES (40, 'c1', 0)$q$), 'stock_on_k', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (40, 'c1', 0)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_k VALUES (40, 'c1', 1)$q$), 'stock_on_k', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (40, 'c1', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main DROP CONSTRAINT stock_on_main_code_key;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock DROP CONSTRAINT stock_code_key;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main DROP CONSTRAINT qty_positive;
ALTER TABLE stock_on_f DROP CONSTRAINT qty_positive;
ALTER TABLE stock_on_g DROP CONSTRAINT qty_positive;
ALTER TABLE stock_on_k DROP CONSTRAINT qty_positive;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock DROP CONSTRAINT qty_positive;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main DROP CONSTRAINT stock_on_main_code_uniq;
ALTER TABLE stock_on_f DROP CONSTRAINT stock_on_f_code_uniq;
ALTER TABLE stock_on_g DROP CONSTRAINT stock_on_g_code_uniq;
ALTER TABLE stock_on_k DROP CONSTRAINT stock_on_k_code_uniq;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock DROP CONSTRAINT stock_code_uniq;
\o
\c
SET client_min_messages = warning;
INSERT INTO stock_on_main VALUES (50, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock VALUES (50, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_f VALUES (60, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO stock VALUES (60, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_g VALUES (70, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO stock VALUES (70, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO stock_on_k VALUES (80, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO stock VALUES (80, 'c1', 0) RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE stock_on_main RENAME CONSTRAINT stock_on_main_pk TO stock_on_main_pkey;
ALTER TABLE stock_on_f RENAME CONSTRAINT stock_on_f_pk TO stock_on_f_pkey;
ALTER TABLE stock_on_g RENAME CONSTRAINT stock_on_g_pk TO stock_on_g_pkey;
ALTER TABLE stock_on_k RENAME CONSTRAINT stock_on_k_pk TO stock_on_k_pkey;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE stock RENAME CONSTRAINT stock_pk TO stock_pkey;
\o
\c
SET client_min_messages = warning;
SELECT replace(refused_by($q$INSERT INTO stock_on_g VALUES (1, 'again', 1)$q$), 'stock_on_g', 'stock');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT replace(refused_by($q$INSERT INTO stock VALUES (1, 'again', 1)$q$), 'stock', 'stock');
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE stock_on_m (id int PRIMARY KEY, code text NOT NULL UNIQUE, qty int NOT NULL, CONSTRAINT qty_pos CHECK (qty > 0));
ALTER TABLE stock_on_m RENAME CONSTRAINT qty_pos TO qty_positive;
ALTER TABLE stock_on_m RENAME CONSTRAINT stock_on_m_code_key TO stock_on_m_code_uniq;
ALTER TABLE stock_on_m RENAME CONSTRAINT stock_on_m_pkey TO stock_on_m_pk;
ALTER TABLE stock_on_m ADD CONSTRAINT qty_pos CHECK (qty < 1000);
ALTER TABLE stock_on_m DROP CONSTRAINT qty_positive;
ALTER TABLE stock_on_m DROP CONSTRAINT stock_on_m_code_uniq;
ALTER TABLE stock_on_m RENAME CONSTRAINT stock_on_m_pk TO stock_on_m_pkey;
SET session_replication_role = replica;
INSERT INTO stock_on_m SELECT * FROM stock_on_main;
CREATE TABLE stock_on_base_of_m AS SELECT * FROM stock_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO stock_on_m VALUES (90, 'm90', 1) ON CONFLICT ON CONSTRAINT stock_on_m_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO stock VALUES (90, 'm90', 1) ON CONFLICT ON CONSTRAINT stock_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_m b FULL JOIN stock_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_stock AS SELECT coalesce(b.id, o.id) AS id FROM stock_on_m b FULL JOIN stock_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM stock_on_main WHERE id IN (SELECT id FROM moved_stock);
INSERT INTO stock_on_main SELECT * FROM stock_on_m WHERE id IN (SELECT id FROM moved_stock);
DELETE FROM stock_on_m;
DELETE FROM stock_on_base_of_m;
INSERT INTO stock_on_m SELECT * FROM stock_on_main;
INSERT INTO stock_on_base_of_m SELECT * FROM stock_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM stock_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM stock r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_f b FULL JOIN stock_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_g b FULL JOIN stock_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_k b FULL JOIN stock_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM stock_on_m b FULL JOIN stock_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'stock'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE stock_on_main, stock, stock_on_f, stock_on_base_of_f, stock_on_g, stock_on_base_of_g, stock_on_k, stock_on_base_of_k, stock_on_m, stock_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION refused_by(text);
