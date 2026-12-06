\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, pos int NOT NULL, who text, CONSTRAINT shop_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE shop_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT shop_kids_fk FOREIGN KEY (pid) REFERENCES shop DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE shop_slots (id int PRIMARY KEY, during int4range, CONSTRAINT shop_slots_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO shop_slots VALUES (1, '[1,5)'), (2, '[10,20)');
CREATE TABLE twin (id int PRIMARY KEY, pos int NOT NULL, who text, CONSTRAINT twin_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
CREATE TABLE twin_kids (id int PRIMARY KEY, pid int, note text, CONSTRAINT twin_kids_fk FOREIGN KEY (pid) REFERENCES twin DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_kids VALUES (10, 1, 'a'), (20, 2, 'b');
CREATE TABLE twin_slots (id int PRIMARY KEY, during int4range, CONSTRAINT twin_slots_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);
INSERT INTO twin_slots VALUES (1, '[1,5)'), (2, '[10,20)');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_kids');
SELECT rowbranch.enable('shop_slots');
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
BEGIN; INSERT INTO twin_kids VALUES (30, 999, 'late'); CLUSTER twin_kids USING twin_kids_pkey;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (30, 999, 'late'); CLUSTER shop_kids USING shop_kids_pkey;
\c
SET client_min_messages = warning;
BEGIN; UPDATE twin SET pos = 2 WHERE id = 1; CLUSTER twin USING twin_pkey;
\c
SET client_min_messages = warning;
BEGIN; UPDATE shop SET pos = 2 WHERE id = 1; CLUSTER shop USING shop_pkey;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_slots VALUES (3, '[2,3)'); CLUSTER twin_slots USING twin_slots_pkey;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_slots VALUES (3, '[2,3)'); CLUSTER shop_slots USING shop_slots_pkey;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM twin WHERE id = 2; CLUSTER twin USING twin_pkey;
\c
SET client_min_messages = warning;
BEGIN; DELETE FROM shop WHERE id = 2; CLUSTER shop USING shop_pkey;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (33, 3, 'kept'); CLUSTER twin_slots USING twin_slots_pkey; COMMIT; SELECT 'clustered';
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO shop_kids VALUES (33, 3, 'kept'); CLUSTER shop_slots USING shop_slots_pkey; COMMIT; SELECT 'clustered';
\c
SET client_min_messages = warning;
BEGIN; CLUSTER twin_kids USING twin_kids_pkey; COMMIT; SELECT 'clustered';
\c
SET client_min_messages = warning;
BEGIN; CLUSTER shop_kids USING shop_kids_pkey; COMMIT; SELECT 'clustered';
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_kids), (SELECT count(*) FROM twin_slots);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_kids), (SELECT count(*) FROM shop_slots);
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin_kids VALUES (31, 998, 'late'); CLUSTER twin_kids USING twin_kids_pkey;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop_kids VALUES (31, 998, 'late'); CLUSTER shop_kids USING shop_kids_pkey;
\c
SET client_min_messages = warning;
INSERT INTO twin_kids VALUES (35, 5, 'f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_kids VALUES (35, 5, 'f') RETURNING id;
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
SELECT to_jsonb(r) FROM twin_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_kids r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_slots r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_slots r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_kids, twin_slots, shop, shop_kids, shop_slots;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
