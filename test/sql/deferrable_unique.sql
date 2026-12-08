\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE seats_on_main (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
INSERT INTO seats_on_main SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seats (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
INSERT INTO seats SELECT k, k, 'w' || k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('seats');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE seats_on_f (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
SET session_replication_role = replica;
INSERT INTO seats_on_f SELECT * FROM seats_on_main;
CREATE TABLE seats_on_base_of_f AS SELECT * FROM seats_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE seats_on_g (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
SET session_replication_role = replica;
INSERT INTO seats_on_g SELECT * FROM seats_on_main;
CREATE TABLE seats_on_base_of_g AS SELECT * FROM seats_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE seats_on_f SET pos = 2 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE seats SET pos = 2 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE seats_on_main ADD CONSTRAINT seats_on_main_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats_on_f ADD CONSTRAINT seats_on_f_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
UPDATE seats_on_f SET pos = 1 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE seats SET pos = 1 WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE seats_on_main ADD CONSTRAINT seats_on_main_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats_on_f ADD CONSTRAINT seats_on_f_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats_on_g ADD CONSTRAINT seats_on_g_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE seats_on_main ADD CONSTRAINT seats_on_main_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE seats ADD CONSTRAINT seats_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE seats_on_main ADD CONSTRAINT seats_on_main_who_key UNIQUE (who) DEFERRABLE;
ALTER TABLE seats_on_f ADD CONSTRAINT seats_on_f_who_key UNIQUE (who) DEFERRABLE;
ALTER TABLE seats_on_g ADD CONSTRAINT seats_on_g_who_key UNIQUE (who) DEFERRABLE;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE seats ADD CONSTRAINT seats_who_key UNIQUE (who) DEFERRABLE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE seats_on_k (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
ALTER TABLE seats_on_k ADD CONSTRAINT seats_on_k_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats_on_k ADD CONSTRAINT seats_on_k_who_key UNIQUE (who) DEFERRABLE;
SET session_replication_role = replica;
INSERT INTO seats_on_k SELECT * FROM seats_on_f;
CREATE TABLE seats_on_base_of_k AS SELECT * FROM seats_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_main SET pos = 3 WHERE id = 2; UPDATE seats_on_main SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats_on_main WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats SET pos = 3 WHERE id = 2; UPDATE seats SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_main SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats_on_main WHERE id = 4;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_main_pos_key IMMEDIATE; UPDATE seats_on_main SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_pos_key IMMEDIATE; UPDATE seats SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_main SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_main SET pos = 5 WHERE id = 4; UPDATE seats_on_main SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats_on_main WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; UPDATE seats SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats_on_main SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats_on_main WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_main VALUES (100, 6, 'dup pos 100');
\c
SET client_min_messages = warning;
INSERT INTO seats VALUES (100, 6, 'dup pos 100');
\c
SET client_min_messages = warning;
INSERT INTO seats_on_main VALUES (100, 100, 'new 100') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats VALUES (100, 100, 'new 100') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_main VALUES (100 + 1, 6, 'arbiter 100') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats VALUES (100 + 1, 6, 'arbiter 100') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_main VALUES (100 + 1, 6, 'no target 100') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats VALUES (100 + 1, 6, 'no target 100') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
UPDATE seats_on_main SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_main SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_main SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
UPDATE seats SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_main_who_key DEFERRED; UPDATE seats_on_main SET who = 'w1' WHERE id = 7; UPDATE seats_on_main SET who = 'w7' WHERE id = 1; UPDATE seats_on_main SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats_on_main WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_who_key DEFERRED; UPDATE seats SET who = 'w1' WHERE id = 7; UPDATE seats SET who = 'w7' WHERE id = 1; UPDATE seats SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats_on_main SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
DELETE FROM seats_on_main WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM seats WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_main VALUES (8, 9, 'w8 again 100') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats VALUES (8, 9, 'w8 again 100') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_f SET pos = 3 WHERE id = 2; UPDATE seats_on_f SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats_on_f WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE seats SET pos = 3 WHERE id = 2; UPDATE seats SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_f SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats_on_f WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_f_pos_key IMMEDIATE; UPDATE seats_on_f SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS seats_pos_key IMMEDIATE; UPDATE seats SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_f SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_f SET pos = 5 WHERE id = 4; UPDATE seats_on_f SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats_on_f WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; UPDATE seats SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats_on_f SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats_on_f WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SAVEPOINT s; UPDATE seats SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_f VALUES (110, 6, 'dup pos 110');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (110, 6, 'dup pos 110');
\c
SET client_min_messages = warning;
INSERT INTO seats_on_f VALUES (110, 110, 'new 110') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (110, 110, 'new 110') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_f VALUES (110 + 1, 6, 'arbiter 110') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (110 + 1, 6, 'arbiter 110') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_f VALUES (110 + 1, 6, 'no target 110') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (110 + 1, 6, 'no target 110') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
UPDATE seats_on_f SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE seats SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_f SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE seats SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_f SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE seats SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_f_who_key DEFERRED; UPDATE seats_on_f SET who = 'w1' WHERE id = 7; UPDATE seats_on_f SET who = 'w7' WHERE id = 1; UPDATE seats_on_f SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats_on_f WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS seats_who_key DEFERRED; UPDATE seats SET who = 'w1' WHERE id = 7; UPDATE seats SET who = 'w7' WHERE id = 1; UPDATE seats SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats_on_f SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
DELETE FROM seats_on_f WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM seats WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_f VALUES (8, 9, 'w8 again 110') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO seats VALUES (8, 9, 'w8 again 110') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_g SET pos = 3 WHERE id = 2; UPDATE seats_on_g SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats_on_g WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; UPDATE seats SET pos = 3 WHERE id = 2; UPDATE seats SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_g SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats_on_g WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_g_pos_key IMMEDIATE; UPDATE seats_on_g SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS seats_pos_key IMMEDIATE; UPDATE seats SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_g SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_g SET pos = 5 WHERE id = 4; UPDATE seats_on_g SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats_on_g WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; UPDATE seats SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats_on_g SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats_on_g WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SAVEPOINT s; UPDATE seats SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_g VALUES (120, 6, 'dup pos 120');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO seats VALUES (120, 6, 'dup pos 120');
\c
SET client_min_messages = warning;
INSERT INTO seats_on_g VALUES (120, 120, 'new 120') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO seats VALUES (120, 120, 'new 120') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_g VALUES (120 + 1, 6, 'arbiter 120') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO seats VALUES (120 + 1, 6, 'arbiter 120') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_g VALUES (120 + 1, 6, 'no target 120') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO seats VALUES (120 + 1, 6, 'no target 120') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
UPDATE seats_on_g SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE seats SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_g SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE seats SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_g SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE seats SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_g_who_key DEFERRED; UPDATE seats_on_g SET who = 'w1' WHERE id = 7; UPDATE seats_on_g SET who = 'w7' WHERE id = 1; UPDATE seats_on_g SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats_on_g WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS seats_who_key DEFERRED; UPDATE seats SET who = 'w1' WHERE id = 7; UPDATE seats SET who = 'w7' WHERE id = 1; UPDATE seats SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats_on_g SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
DELETE FROM seats_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM seats WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_g VALUES (8, 9, 'w8 again 120') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO seats VALUES (8, 9, 'w8 again 120') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_k SET pos = 3 WHERE id = 2; UPDATE seats_on_k SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats_on_k WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; UPDATE seats SET pos = 3 WHERE id = 2; UPDATE seats SET pos = 2 WHERE id = 3; COMMIT; SELECT id, pos FROM seats WHERE id IN (2, 3) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_k SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats_on_k WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_k_pos_key IMMEDIATE; UPDATE seats_on_k SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; SET CONSTRAINTS seats_pos_key IMMEDIATE; UPDATE seats SET pos = 5 WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_k SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_k SET pos = 5 WHERE id = 4; UPDATE seats_on_k SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats_on_k WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; UPDATE seats SET pos = 4 WHERE id = 4; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats_on_k SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats_on_k WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; SAVEPOINT s; UPDATE seats SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_k VALUES (130, 6, 'dup pos 130');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO seats VALUES (130, 6, 'dup pos 130');
\c
SET client_min_messages = warning;
INSERT INTO seats_on_k VALUES (130, 130, 'new 130') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO seats VALUES (130, 130, 'new 130') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_k VALUES (130 + 1, 6, 'arbiter 130') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO seats VALUES (130 + 1, 6, 'arbiter 130') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_k VALUES (130 + 1, 6, 'no target 130') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO seats VALUES (130 + 1, 6, 'no target 130') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
UPDATE seats_on_k SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE seats SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_k SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE seats SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_k SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE seats SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_k_who_key DEFERRED; UPDATE seats_on_k SET who = 'w1' WHERE id = 7; UPDATE seats_on_k SET who = 'w7' WHERE id = 1; UPDATE seats_on_k SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats_on_k WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; SET CONSTRAINTS seats_who_key DEFERRED; UPDATE seats SET who = 'w1' WHERE id = 7; UPDATE seats SET who = 'w7' WHERE id = 1; UPDATE seats SET who = 'w1x' WHERE id = 7; COMMIT; SELECT id, who FROM seats WHERE id IN (1, 7) \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats_on_k SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
DELETE FROM seats_on_k WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM seats WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_k VALUES (8, 9, 'w8 again 130') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO seats VALUES (8, 9, 'w8 again 130') RETURNING id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_f b FULL JOIN seats_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_g b FULL JOIN seats_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_k b FULL JOIN seats_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE seats_on_main DROP CONSTRAINT seats_on_main_who_key;
ALTER TABLE seats_on_f DROP CONSTRAINT seats_on_f_who_key;
ALTER TABLE seats_on_g DROP CONSTRAINT seats_on_g_who_key;
ALTER TABLE seats_on_k DROP CONSTRAINT seats_on_k_who_key;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE seats DROP CONSTRAINT seats_who_key;
\o
\c
SET client_min_messages = warning;
UPDATE seats_on_g SET who = 'same' WHERE id IN (2, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE seats SET who = 'same' WHERE id IN (2, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE seats_on_m (id int PRIMARY KEY, pos int NOT NULL, who text NOT NULL);
ALTER TABLE seats_on_m ADD CONSTRAINT seats_on_m_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE seats_on_m ADD CONSTRAINT seats_on_m_who_key UNIQUE (who) DEFERRABLE;
ALTER TABLE seats_on_m DROP CONSTRAINT seats_on_m_who_key;
SET session_replication_role = replica;
INSERT INTO seats_on_m SELECT * FROM seats_on_main;
CREATE TABLE seats_on_base_of_m AS SELECT * FROM seats_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_m SET pos = 3 WHERE id = 2; UPDATE seats_on_m SET pos = 2 WHERE id = 3; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; UPDATE seats SET pos = 3 WHERE id = 2; UPDATE seats SET pos = 2 WHERE id = 3; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_m SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SELECT id, pos FROM seats_on_m WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_m_pos_key IMMEDIATE; UPDATE seats_on_m SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; SET CONSTRAINTS seats_pos_key IMMEDIATE; UPDATE seats SET pos = 5 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_m SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; SET CONSTRAINTS ALL IMMEDIATE; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; UPDATE seats_on_m SET pos = 5 WHERE id = 4; UPDATE seats_on_m SET pos = 4 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; UPDATE seats SET pos = 5 WHERE id = 4; UPDATE seats SET pos = 4 WHERE id = 4; COMMIT;
\c
SET client_min_messages = warning;
BEGIN; SAVEPOINT s; UPDATE seats_on_m SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats_on_m WHERE id = 4;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; SAVEPOINT s; UPDATE seats SET pos = 5 WHERE id = 4; ROLLBACK TO s; COMMIT; SELECT id, pos FROM seats WHERE id = 4;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_m VALUES (200, 6, 'dup pos 200');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO seats VALUES (200, 6, 'dup pos 200');
\c
SET client_min_messages = warning;
INSERT INTO seats_on_m VALUES (200, 200, 'new 200') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO seats VALUES (200, 200, 'new 200') RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_m VALUES (200 + 1, 6, 'arbiter 200') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO seats VALUES (200 + 1, 6, 'arbiter 200') ON CONFLICT (pos) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_m VALUES (200 + 1, 6, 'no target 200') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO seats VALUES (200 + 1, 6, 'no target 200') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
UPDATE seats_on_m SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE seats SET pos = pos + 1 WHERE id <= 8 RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_m SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE seats SET who = CASE who WHEN 'w5' THEN 'w6' ELSE 'w5' END WHERE id IN (5, 6) RETURNING id, who \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE seats_on_m SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE seats SET who = 'w1' WHERE id = 7;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS seats_on_m_who_key DEFERRED;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; SET CONSTRAINTS seats_who_key DEFERRED;
\c
SET client_min_messages = warning;
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats_on_m SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE seats SET who = 'w2' WHERE id = 8; COMMIT;
\c
SET client_min_messages = warning;
DELETE FROM seats_on_m WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM seats WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO seats_on_m VALUES (8, 9, 'w8 again 200') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO seats VALUES (8, 9, 'w8 again 200') RETURNING id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_m b FULL JOIN seats_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_seats AS SELECT coalesce(b.id, o.id) AS id FROM seats_on_m b FULL JOIN seats_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM seats_on_main WHERE id IN (SELECT id FROM moved_seats);
INSERT INTO seats_on_main SELECT * FROM seats_on_m WHERE id IN (SELECT id FROM moved_seats);
DELETE FROM seats_on_m;
DELETE FROM seats_on_base_of_m;
INSERT INTO seats_on_m SELECT * FROM seats_on_main;
INSERT INTO seats_on_base_of_m SELECT * FROM seats_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM seats_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM seats r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_f b FULL JOIN seats_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_g b FULL JOIN seats_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_k b FULL JOIN seats_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM seats_on_m b FULL JOIN seats_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'seats'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE seats_on_main, seats, seats_on_f, seats_on_base_of_f, seats_on_g, seats_on_base_of_g, seats_on_k, seats_on_base_of_k, seats_on_m, seats_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
