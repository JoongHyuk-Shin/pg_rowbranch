\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
DROP DATABASE IF EXISTS rb_rd;
\o
\c
\o /dev/null
DROP ROLE IF EXISTS rd_stranger;
\o
\c
\o /dev/null
CREATE DATABASE rb_rd;
\o
\c
\o /dev/null
CREATE ROLE rd_stranger;
\o
\c rb_rd :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_a_towns (id int PRIMARY KEY, name text) \; INSERT INTO twin_a_towns SELECT k, 'town' || k FROM generate_series(1, 5) k \;
CREATE UNIQUE INDEX twin_a_towns_name ON twin_a_towns (name) \;
CREATE TABLE twin_a_zones (id int UNIQUE, label text) \; INSERT INTO twin_a_zones VALUES (1, 'z1'), (2, 'z2') \; ALTER TABLE twin_a_zones ADD PRIMARY KEY (id) \;
CREATE TABLE twin_a_areas (id int UNIQUE, label text) \; INSERT INTO twin_a_areas VALUES (1, 'a1'), (2, 'a2') \; ALTER TABLE twin_a_areas ADD PRIMARY KEY (id) \;
CREATE TABLE twin_a (id int PRIMARY KEY, town_id int, town_name text, zone_id int, area_id int) \;
INSERT INTO twin_a SELECT k, k % 5 + 1, 'town' || (k % 5 + 1), k % 2 + 1, k % 2 + 1 FROM generate_series(1, 6) k;
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_a_towns (id int PRIMARY KEY, name text) \; INSERT INTO shop_a_towns SELECT k, 'town' || k FROM generate_series(1, 5) k \;
CREATE UNIQUE INDEX shop_a_towns_name ON shop_a_towns (name) \;
CREATE TABLE shop_a_zones (id int UNIQUE, label text) \; INSERT INTO shop_a_zones VALUES (1, 'z1'), (2, 'z2') \; ALTER TABLE shop_a_zones ADD PRIMARY KEY (id) \;
CREATE TABLE shop_a_areas (id int UNIQUE, label text) \; INSERT INTO shop_a_areas VALUES (1, 'a1'), (2, 'a2') \; ALTER TABLE shop_a_areas ADD PRIMARY KEY (id) \;
CREATE TABLE shop_a (id int PRIMARY KEY, town_id int, town_name text, zone_id int, area_id int) \;
INSERT INTO shop_a SELECT k, k % 5 + 1, 'town' || (k % 5 + 1), k % 2 + 1, k % 2 + 1 FROM generate_series(1, 6) k;
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_a');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_b (id int PRIMARY KEY, code int NOT NULL UNIQUE, val text) \;
INSERT INTO twin_b SELECT k, k * 10, 'v' || k FROM generate_series(1, 6) k \;
CREATE UNIQUE INDEX twin_b_val ON twin_b (val) \;
CREATE TABLE twin_b_notes (id int PRIMARY KEY, ref int REFERENCES twin_b (code), tag text REFERENCES twin_b (val), body text) \;
INSERT INTO twin_b_notes VALUES (1, 10, 'v1', 'n1'), (2, 20, 'v2', 'n2') \;
CREATE TABLE twin_b_items (id int PRIMARY KEY, code int) \; INSERT INTO twin_b_items VALUES (1, 20);
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_b (id int PRIMARY KEY, code int NOT NULL UNIQUE, val text) \;
INSERT INTO shop_b SELECT k, k * 10, 'v' || k FROM generate_series(1, 6) k \;
CREATE UNIQUE INDEX shop_b_val ON shop_b (val) \;
CREATE TABLE shop_b_notes (id int PRIMARY KEY, ref int REFERENCES shop_b (code), tag text REFERENCES shop_b (val), body text) \;
INSERT INTO shop_b_notes VALUES (1, 10, 'v1', 'n1'), (2, 20, 'v2', 'n2') \;
CREATE TABLE shop_b_items (id int PRIMARY KEY, code int) \; INSERT INTO shop_b_items VALUES (1, 20);
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_b');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_b_items');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_c_towns (id int PRIMARY KEY, name text) \; INSERT INTO twin_c_towns VALUES (1, 'a'), (2, 'b') \;
CREATE TABLE twin_c (id int PRIMARY KEY, town_id int) \; INSERT INTO twin_c VALUES (1, 1);
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_c_towns (id int PRIMARY KEY, name text) \; INSERT INTO shop_c_towns VALUES (1, 'a'), (2, 'b') \;
CREATE TABLE shop_c (id int PRIMARY KEY, town_id int) \; INSERT INTO shop_c VALUES (1, 1);
GRANT USAGE ON SCHEMA public TO rd_stranger;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_c');
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE twin_c ADD CONSTRAINT twin_c_town_fk FOREIGN KEY (town_id) REFERENCES twin_c_towns;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE shop_c ADD CONSTRAINT shop_c_town_fk FOREIGN KEY (town_id) REFERENCES shop_c_towns;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('shop_c_towns');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a ADD CONSTRAINT twin_a_town_fk FOREIGN KEY (town_id) REFERENCES twin_a_towns;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a ADD CONSTRAINT shop_a_town_fk FOREIGN KEY (town_id) REFERENCES shop_a_towns;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a ADD CONSTRAINT twin_a_name_fk FOREIGN KEY (town_name) REFERENCES twin_a_towns (name);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a ADD CONSTRAINT shop_a_name_fk FOREIGN KEY (town_name) REFERENCES shop_a_towns (name);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a ADD CONSTRAINT twin_a_zone_fk FOREIGN KEY (zone_id) REFERENCES twin_a_zones (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a ADD CONSTRAINT shop_a_zone_fk FOREIGN KEY (zone_id) REFERENCES shop_a_zones (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a ADD CONSTRAINT twin_a_area_fk FOREIGN KEY (area_id) REFERENCES twin_a_areas;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a ADD CONSTRAINT shop_a_area_fk FOREIGN KEY (area_id) REFERENCES shop_a_areas;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE twin_a_zones DROP CONSTRAINT twin_a_zones_pkey \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE shop_a_zones DROP CONSTRAINT shop_a_zones_pkey \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE twin_a_areas DROP CONSTRAINT twin_a_areas_id_key \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE shop_a_areas DROP CONSTRAINT shop_a_areas_id_key \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_areas DROP CONSTRAINT twin_a_areas_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_areas DROP CONSTRAINT shop_a_areas_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET ROLE rd_stranger \; ALTER TABLE twin_a_towns DROP CONSTRAINT twin_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET ROLE rd_stranger \; ALTER TABLE shop_a_towns DROP CONSTRAINT shop_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET ROLE rd_stranger \; DROP INDEX twin_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SET ROLE rd_stranger \; DROP INDEX shop_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX CONCURRENTLY twin_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX CONCURRENTLY shop_a_towns_name;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_towns DROP CONSTRAINT IF EXISTS twin_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_towns DROP CONSTRAINT IF EXISTS shop_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_towns DROP CONSTRAINT twin_a_towns_pkey, ADD PRIMARY KEY (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_towns DROP CONSTRAINT shop_a_towns_pkey, ADD PRIMARY KEY (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_zones DROP CONSTRAINT twin_a_zones_id_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_zones DROP CONSTRAINT shop_a_zones_id_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX twin_a_towns_id ON twin_a_towns (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX shop_a_towns_id ON shop_a_towns (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_a_towns_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_a_towns_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX twin_a_towns_id ON twin_a_towns (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX shop_a_towns_id ON shop_a_towns (id);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_towns DROP CONSTRAINT twin_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_towns DROP CONSTRAINT shop_a_towns_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE twin_a_towns DROP CONSTRAINT twin_a_towns_pkey CASCADE \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE shop_a_towns DROP CONSTRAINT shop_a_towns_pkey CASCADE \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (7, 99, 'town1', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_a VALUES (7, 99, 'town1', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (8, 99, 'town1', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_a VALUES (8, 99, 'town1', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_towns DROP CONSTRAINT twin_a_towns_pkey CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_towns DROP CONSTRAINT shop_a_towns_pkey CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (8, 99, 'town1', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_a VALUES (8, 99, 'town1', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (9, 1, 'nowhere', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_a VALUES (9, 1, 'nowhere', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_a_towns_name CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_a_towns_name CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (9, 1, 'nowhere', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_a VALUES (9, 1, 'nowhere', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_zones DROP CONSTRAINT twin_a_zones_id_key CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_zones DROP CONSTRAINT shop_a_zones_id_key CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (10, 1, 'town1', 9) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_a VALUES (10, 1, 'town1', 9) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (11, 1, 'town1', 1, 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_a VALUES (11, 1, 'town1', 1, 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_a_areas DROP CONSTRAINT twin_a_areas_pkey CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_a_areas DROP CONSTRAINT shop_a_areas_pkey CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_a VALUES (11, 1, 'town1', 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_a VALUES (11, 1, 'town1', 1, 9) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_a_towns_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_a_towns_id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b_items ADD CONSTRAINT twin_b_items_fk FOREIGN KEY (code) REFERENCES twin_b (code);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b_items ADD CONSTRAINT shop_b_items_fk FOREIGN KEY (code) REFERENCES shop_b (code);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b DROP CONSTRAINT twin_b_code_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b DROP CONSTRAINT shop_b_code_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b DROP CONSTRAINT IF EXISTS twin_b_code_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b DROP CONSTRAINT IF EXISTS shop_b_code_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_b_val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_b_val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b_notes DROP CONSTRAINT twin_b_notes_ref_fkey, DROP CONSTRAINT twin_b_notes_ref_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b_notes DROP CONSTRAINT shop_b_notes_ref_fkey, DROP CONSTRAINT shop_b_notes_ref_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b_notes DROP CONSTRAINT IF EXISTS twin_b_notes_tag_fkey, DROP CONSTRAINT IF EXISTS twin_b_notes_tag_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b_notes DROP CONSTRAINT IF EXISTS shop_b_notes_tag_fkey, DROP CONSTRAINT IF EXISTS shop_b_notes_tag_fkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_b_notes VALUES (3, 999, 'nope', 'n3');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_b_notes VALUES (3, 999, 'nope', 'n3');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_b_notes VALUES (3, 30, 'nope', 'n3') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_b_notes VALUES (3, 30, 'nope', 'n3') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX twin_b_code2 ON twin_b (code);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
CREATE UNIQUE INDEX shop_b_code2 ON shop_b (code);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_b_code2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_b_code2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX twin_b_val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DROP INDEX shop_b_val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE twin_b DROP CONSTRAINT twin_b_code_key CASCADE \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
BEGIN \; ALTER TABLE shop_b DROP CONSTRAINT shop_b_code_key CASCADE \; ROLLBACK;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM twin_b WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_b WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM twin_b WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_b WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE twin_b DROP CONSTRAINT twin_b_code_key CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE shop_b DROP CONSTRAINT shop_b_code_key CASCADE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM twin_b WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_b WHERE id IN (1, 2) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_b_items VALUES (2, 12345) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_b_items VALUES (2, 12345) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_b VALUES (7, 30, 'v7') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_b VALUES (7, 30, 'v7') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_c VALUES (2, 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO shop_c VALUES (2, 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO twin_c VALUES (2, 2) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_c VALUES (2, 2) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT 'merged' FROM rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_a r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_a r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_a_towns r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_a_towns r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_a_zones r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_a_zones r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_a_areas r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_a_areas r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_b r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_b r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_b_notes r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_b_notes r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_b_items r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_b_items r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_c r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_c r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_c_towns r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_c_towns r;
\c
SELECT string_agg(k.name, ' ' ORDER BY k.name) FROM rowbranch.foreign_keys k;
\c
SELECT string_agg(replace(c.conname, 'twin_', 'shop_'), ' ' ORDER BY replace(c.conname, 'twin_', 'shop_')) FROM pg_constraint c
            WHERE c.contype = 'f' AND c.conrelid::regclass::text LIKE 'twin\_%';
\c
SELECT count(*) FROM pg_trigger t WHERE t.tgrelid = 'shop_b_notes'::regclass AND t.tgname LIKE 'rowbranch\_%';
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_rd;
DROP OWNED BY rd_stranger;
DROP ROLE rd_stranger;
