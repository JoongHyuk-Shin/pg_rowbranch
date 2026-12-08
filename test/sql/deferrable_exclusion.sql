\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_main (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_on_main_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO items_on_main VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE items (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO items VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('items');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_f (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_on_f_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
SET session_replication_role = replica;
INSERT INTO items_on_f SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_f AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_g (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_on_g_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
SET session_replication_role = replica;
INSERT INTO items_on_g SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_g AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
BEGIN; UPDATE items_on_f SET during = '[10,20)' WHERE id = 1; UPDATE items_on_f SET during = '[1,5)' WHERE id = 2; COMMIT; SELECT id, during FROM items_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE items SET during = '[10,20)' WHERE id = 1; UPDATE items SET during = '[1,5)' WHERE id = 2; COMMIT; SELECT id, during FROM items ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (4, '[32,34)', 'd');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (4, '[32,34)', 'd');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO items_on_g VALUES (5, '[12,14)', 'e'); DELETE FROM items_on_g WHERE id = 2; COMMIT; SELECT count(*) FROM items_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; INSERT INTO items VALUES (5, '[12,14)', 'e'); DELETE FROM items WHERE id = 2; COMMIT; SELECT count(*) FROM items;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS items_on_g_no_overlap IMMEDIATE; INSERT INTO items_on_g VALUES (6, '[31,32)', 'f');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS items_no_overlap IMMEDIATE; INSERT INTO items VALUES (6, '[31,32)', 'f');
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO items_on_main VALUES (7, '[3,4)', 'g'); SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO items VALUES (7, '[3,4)', 'g'); SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
INSERT INTO items_on_main VALUES (7, '[50,60)', 'g') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO items VALUES (7, '[50,60)', 'g') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main ADD CONSTRAINT items_on_main_note_excl EXCLUDE (note WITH =) DEFERRABLE;
ALTER TABLE items_on_f ADD CONSTRAINT items_on_f_note_excl EXCLUDE (note WITH =) DEFERRABLE;
ALTER TABLE items_on_g ADD CONSTRAINT items_on_g_note_excl EXCLUDE (note WITH =) DEFERRABLE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items ADD CONSTRAINT items_note_excl EXCLUDE (note WITH =) DEFERRABLE;
\o
\c
SET client_min_messages = warning;
UPDATE items_on_main SET note = CASE note WHEN 'a' THEN 'b' ELSE 'a' END WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE items SET note = CASE note WHEN 'a' THEN 'b' ELSE 'a' END WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (8, '[70,71)', 'a');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (8, '[70,71)', 'a');
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS items_on_g_note_excl DEFERRED; INSERT INTO items_on_g VALUES (8, '[70,71)', 'c'); UPDATE items_on_g SET note = 'c2' WHERE id = 3; COMMIT; SELECT id, note FROM items_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS items_note_excl DEFERRED; INSERT INTO items VALUES (8, '[70,71)', 'c'); UPDATE items SET note = 'c2' WHERE id = 3; COMMIT; SELECT id, note FROM items ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO items_on_g VALUES (9, '[72,73)', 'c2'); COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO items VALUES (9, '[72,73)', 'c2'); COMMIT;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE items_on_main DROP CONSTRAINT items_on_main_no_overlap;
ALTER TABLE items_on_f DROP CONSTRAINT items_on_f_no_overlap;
ALTER TABLE items_on_g DROP CONSTRAINT items_on_g_no_overlap;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE items DROP CONSTRAINT items_no_overlap;
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_f VALUES (9, '[2,3)', 'z') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO items VALUES (9, '[2,3)', 'z') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_k (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_on_k_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
ALTER TABLE items_on_k ADD CONSTRAINT items_on_k_note_excl EXCLUDE (note WITH =) DEFERRABLE;
ALTER TABLE items_on_k DROP CONSTRAINT items_on_k_no_overlap;
SET session_replication_role = replica;
INSERT INTO items_on_k SELECT * FROM items_on_g;
CREATE TABLE items_on_base_of_k AS SELECT * FROM items_on_g;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'g');
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (10, '[80,81)', 'e');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (10, '[80,81)', 'e');
\c
SET client_min_messages = warning;
INSERT INTO items_on_k VALUES (10, '[80,81)', 'k') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO items VALUES (10, '[80,81)', 'k') RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE items_on_m (id int PRIMARY KEY, during int4range NOT NULL, note text, CONSTRAINT items_on_m_no_overlap EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
ALTER TABLE items_on_m ADD CONSTRAINT items_on_m_note_excl EXCLUDE (note WITH =) DEFERRABLE;
ALTER TABLE items_on_m DROP CONSTRAINT items_on_m_no_overlap;
SET session_replication_role = replica;
INSERT INTO items_on_m SELECT * FROM items_on_main;
CREATE TABLE items_on_base_of_m AS SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO items_on_m VALUES (11, '[90,91)', 'm') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO items VALUES (11, '[90,91)', 'm') RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_items AS SELECT coalesce(b.id, o.id) AS id FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM items_on_main WHERE id IN (SELECT id FROM moved_items);
INSERT INTO items_on_main SELECT * FROM items_on_m WHERE id IN (SELECT id FROM moved_items);
DELETE FROM items_on_m;
DELETE FROM items_on_base_of_m;
INSERT INTO items_on_m SELECT * FROM items_on_main;
INSERT INTO items_on_base_of_m SELECT * FROM items_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM items_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM items r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_f b FULL JOIN items_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_g b FULL JOIN items_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_k b FULL JOIN items_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM items_on_m b FULL JOIN items_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'items'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE items_on_main, items, items_on_f, items_on_base_of_f, items_on_g, items_on_base_of_g, items_on_k, items_on_base_of_k, items_on_m, items_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
