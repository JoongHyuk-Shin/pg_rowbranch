\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_main (id int PRIMARY KEY, name text, qty int, note text);
INSERT INTO parts_on_main SELECT k, 'p' || k, k * 10, 'n' || k FROM generate_series(1, 12) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE parts (id int PRIMARY KEY, name text, qty int, note text);
INSERT INTO parts SELECT k, 'p' || k, k * 10, 'n' || k FROM generate_series(1, 12) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('parts');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_f (id int PRIMARY KEY, name text, qty int, note text);
SET session_replication_role = replica;
INSERT INTO parts_on_f SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_f AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_g (id int PRIMARY KEY, name text, qty int, note text);
SET session_replication_role = replica;
INSERT INTO parts_on_g SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_g AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET name = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET name = NULL WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET note = NULL WHERE id IN (4, 8) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE parts SET note = NULL WHERE id IN (4, 8) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET note = NULL WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET note = NULL WHERE id = 12 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_name_nn NOT NULL name;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_name_nn NOT NULL name;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_name_nn NOT NULL name;
\o
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET name = 'p3 again' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET name = 'p3 again' WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_name_nn NOT NULL name;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_name_nn NOT NULL name;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_name_nn NOT NULL name;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_name_nn NOT NULL name;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_name_nn NOT NULL name;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_name_nn NOT NULL name;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_name_nn NOT NULL name;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_name_nn NOT NULL name;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_name_again NOT NULL name;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_name_again NOT NULL name;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_qty_nn NOT NULL qty NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_qty_nn NOT NULL qty NOT VALID;
\o
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET qty = NULL WHERE id = 7;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET qty = NULL WHERE id = 7;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main VALIDATE CONSTRAINT parts_on_main_qty_nn;
ALTER TABLE parts_on_f VALIDATE CONSTRAINT parts_on_f_qty_nn;
ALTER TABLE parts_on_g VALIDATE CONSTRAINT parts_on_g_qty_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts VALIDATE CONSTRAINT parts_qty_nn;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_note_nn NOT NULL note NOT VALID;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_note_nn NOT NULL note NOT VALID;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_note_nn NOT NULL note NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_note_nn NOT NULL note NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main VALIDATE CONSTRAINT parts_on_main_note_nn;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts VALIDATE CONSTRAINT parts_note_nn;
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (50, 'g', 5, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (50, 'g', 5, NULL);
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET note = 'filled' WHERE note IS NULL RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE parts SET note = 'filled' WHERE note IS NULL RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET note = 'filled' WHERE note IS NULL RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET note = 'filled' WHERE note IS NULL RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET note = 'filled' WHERE note IS NULL RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET note = 'filled' WHERE note IS NULL RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main VALIDATE CONSTRAINT parts_on_main_note_nn;
ALTER TABLE parts_on_f VALIDATE CONSTRAINT parts_on_f_note_nn;
ALTER TABLE parts_on_g VALIDATE CONSTRAINT parts_on_g_note_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts VALIDATE CONSTRAINT parts_note_nn;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_qty_pos CHECK (qty > 0) NOT ENFORCED;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_qty_pos CHECK (qty > 0) NOT ENFORCED;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_qty_pos CHECK (qty > 0) NOT ENFORCED;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_qty_pos CHECK (qty > 0) NOT ENFORCED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ADD CONSTRAINT parts_on_main_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
ALTER TABLE parts_on_f ADD CONSTRAINT parts_on_f_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
ALTER TABLE parts_on_g ADD CONSTRAINT parts_on_g_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ADD CONSTRAINT parts_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_k (id int PRIMARY KEY, name text, qty int, note text);
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_name_nn NOT NULL name;
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_name_nn NOT NULL name;
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE parts_on_k VALIDATE CONSTRAINT parts_on_k_qty_nn;
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_note_nn NOT NULL note NOT VALID;
ALTER TABLE parts_on_k VALIDATE CONSTRAINT parts_on_k_note_nn;
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_qty_pos CHECK (qty > 0) NOT ENFORCED;
ALTER TABLE parts_on_k ADD CONSTRAINT parts_on_k_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
SET session_replication_role = replica;
INSERT INTO parts_on_k SELECT * FROM parts_on_f;
CREATE TABLE parts_on_base_of_k AS SELECT * FROM parts_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (100, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (100, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (100 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (100 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (100 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (100 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (100 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (100 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_main SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
UPDATE parts SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_main VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
INSERT INTO parts VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
MERGE INTO parts_on_main p USING (VALUES (100 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
MERGE INTO parts p USING (VALUES (100 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (110, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (110, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (110 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (110 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (110 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (110 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (110 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (110 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_f SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE parts SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_f VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO parts VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
MERGE INTO parts_on_f p USING (VALUES (110 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO parts p USING (VALUES (110 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (120, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (120, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (120 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (120 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (120 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (120 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (120 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (120 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_g SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE parts SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_g VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO parts VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
MERGE INTO parts_on_g p USING (VALUES (120 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO parts p USING (VALUES (120 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (130, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (130, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (130 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (130 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (130 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (130 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (130 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (130 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_k SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE parts SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts_on_k SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE parts SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts_on_k SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE parts SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_k SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE parts SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_k VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO parts VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
MERGE INTO parts_on_k p USING (VALUES (130 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
MERGE INTO parts p USING (VALUES (130 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_f b FULL JOIN parts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_g b FULL JOIN parts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_k b FULL JOIN parts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN name DROP NOT NULL;
ALTER TABLE parts_on_f ALTER COLUMN name DROP NOT NULL;
ALTER TABLE parts_on_g ALTER COLUMN name DROP NOT NULL;
ALTER TABLE parts_on_k ALTER COLUMN name DROP NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN name DROP NOT NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main DROP CONSTRAINT parts_on_main_qty_nn;
ALTER TABLE parts_on_f DROP CONSTRAINT parts_on_f_qty_nn;
ALTER TABLE parts_on_g DROP CONSTRAINT parts_on_g_qty_nn;
ALTER TABLE parts_on_k DROP CONSTRAINT parts_on_k_qty_nn;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts DROP CONSTRAINT parts_qty_nn;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main DROP CONSTRAINT parts_on_main_qty_pos;
ALTER TABLE parts_on_f DROP CONSTRAINT parts_on_f_qty_pos;
ALTER TABLE parts_on_g DROP CONSTRAINT parts_on_g_qty_pos;
ALTER TABLE parts_on_k DROP CONSTRAINT parts_on_k_qty_pos;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts DROP CONSTRAINT parts_qty_pos;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE parts_on_main ALTER COLUMN qty SET NOT NULL;
ALTER TABLE parts_on_f ALTER COLUMN qty SET NOT NULL;
ALTER TABLE parts_on_g ALTER COLUMN qty SET NOT NULL;
ALTER TABLE parts_on_k ALTER COLUMN qty SET NOT NULL;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE parts ALTER COLUMN qty SET NOT NULL;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE parts_on_m (id int PRIMARY KEY, name text, qty int, note text);
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_name_nn NOT NULL name;
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_name_nn NOT NULL name;
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_qty_nn NOT NULL qty NOT VALID;
ALTER TABLE parts_on_m VALIDATE CONSTRAINT parts_on_m_qty_nn;
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_note_nn NOT NULL note NOT VALID;
ALTER TABLE parts_on_m VALIDATE CONSTRAINT parts_on_m_note_nn;
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_qty_pos CHECK (qty > 0) NOT ENFORCED;
ALTER TABLE parts_on_m ADD CONSTRAINT parts_on_m_name_len CHECK (length(name) < 20) NOT ENFORCED NOT VALID;
ALTER TABLE parts_on_m ALTER COLUMN name DROP NOT NULL;
ALTER TABLE parts_on_m DROP CONSTRAINT parts_on_m_qty_nn;
ALTER TABLE parts_on_m DROP CONSTRAINT parts_on_m_qty_pos;
ALTER TABLE parts_on_m ALTER COLUMN qty SET NOT NULL;
SET session_replication_role = replica;
INSERT INTO parts_on_m SELECT * FROM parts_on_main;
CREATE TABLE parts_on_base_of_m AS SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO parts_on_m VALUES (200, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO parts VALUES (200, NULL, 5, 'no name');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_m VALUES (200 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO parts VALUES (200 + 2, 'new', NULL, 'no qty');
\c
SET client_min_messages = warning;
INSERT INTO parts_on_m VALUES (200 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO parts VALUES (200 + 3, 'new', -5, NULL);
\c
SET client_min_messages = warning;
INSERT INTO parts_on_m VALUES (200 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO parts VALUES (200 + 4, 'new', 5, 'fine') RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_m SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE parts SET name = NULL WHERE id = 1;
\c
SET client_min_messages = warning;
UPDATE parts_on_m SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE parts SET qty = NULL WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE parts_on_m SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE parts SET qty = qty - 1000 WHERE id = 5 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE parts_on_m SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE parts SET note = NULL WHERE id = 6;
\c
SET client_min_messages = warning;
INSERT INTO parts_on_m VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO parts VALUES (1, NULL, 1, 'x') ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
\c
SET client_min_messages = warning;
MERGE INTO parts_on_m p USING (VALUES (200 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
MERGE INTO parts p USING (VALUES (200 + 1)) s(id) ON p.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, NULL, 1, 'merge');
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_m b FULL JOIN parts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_parts AS SELECT coalesce(b.id, o.id) AS id FROM parts_on_m b FULL JOIN parts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM parts_on_main WHERE id IN (SELECT id FROM moved_parts);
INSERT INTO parts_on_main SELECT * FROM parts_on_m WHERE id IN (SELECT id FROM moved_parts);
DELETE FROM parts_on_m;
DELETE FROM parts_on_base_of_m;
INSERT INTO parts_on_m SELECT * FROM parts_on_main;
INSERT INTO parts_on_base_of_m SELECT * FROM parts_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM parts_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM parts r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_f b FULL JOIN parts_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_g b FULL JOIN parts_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_k b FULL JOIN parts_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM parts_on_m b FULL JOIN parts_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'parts'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE parts_on_main, parts, parts_on_f, parts_on_base_of_f, parts_on_g, parts_on_base_of_g, parts_on_k, parts_on_base_of_k, parts_on_m, parts_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
