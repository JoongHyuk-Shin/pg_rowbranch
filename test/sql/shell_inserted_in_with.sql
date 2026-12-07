\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_inserted_in_with;
CREATE DATABASE rb_inserted_in_with;
\c rb_inserted_in_with :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE p (id int PRIMARY KEY, note text) \;
INSERT INTO p SELECT k, 'p' FROM generate_series(1, 60) k \;
CREATE TABLE cc (id int PRIMARY KEY, pid int REFERENCES p ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE cn (id int PRIMARY KEY, pid int REFERENCES p ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE cd (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES p ON DELETE SET DEFAULT ON UPDATE SET DEFAULT) \;
CREATE TABLE cx (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES p ON DELETE SET DEFAULT) \;
CREATE TABLE ca (id int PRIMARY KEY, pid int REFERENCES p) \;
CREATE TABLE cr (id int PRIMARY KEY, pid int REFERENCES p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
INSERT INTO cc VALUES (500, 2), (1500, 32) \;
INSERT INTO cn VALUES (500, 2), (1500, 32) \;
INSERT INTO cd VALUES (500, 2), (1500, 32) \;
INSERT INTO ca VALUES (500, 2), (1500, 32) \;
CREATE TABLE q (a int, b int, note text, PRIMARY KEY (a, b)) \;
INSERT INTO q SELECT k, k, 'q' FROM generate_series(1, 60) k \;
CREATE TABLE qc (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES q ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE qn (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES q ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE sc (id int PRIMARY KEY, pid int REFERENCES sc ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE sn (id int PRIMARY KEY, pid int REFERENCES sn ON DELETE SET NULL) \;
CREATE TABLE sd (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES sd ON DELETE SET DEFAULT) \;
CREATE TABLE sa (id int PRIMARY KEY, pid int REFERENCES sa) \;
CREATE TABLE sx (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES sx ON DELETE SET DEFAULT) \;
INSERT INTO sx (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k \;
INSERT INTO sc (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k \;
INSERT INTO sn (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k \;
INSERT INTO sd (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k \;
INSERT INTO sa (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k;
CREATE TABLE p_p (id int PRIMARY KEY, note text) \;
INSERT INTO p_p SELECT k, 'p' FROM generate_series(1, 60) k \;
CREATE TABLE cc_p (id int PRIMARY KEY, pid int REFERENCES p_p ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE cn_p (id int PRIMARY KEY, pid int REFERENCES p_p ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE cd_p (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES p_p ON DELETE SET DEFAULT ON UPDATE SET DEFAULT) \;
CREATE TABLE cx_p (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES p_p ON DELETE SET DEFAULT) \;
CREATE TABLE ca_p (id int PRIMARY KEY, pid int REFERENCES p_p) \;
CREATE TABLE cr_p (id int PRIMARY KEY, pid int REFERENCES p_p ON DELETE RESTRICT ON UPDATE RESTRICT) \;
INSERT INTO cc_p VALUES (500, 2), (1500, 32) \;
INSERT INTO cn_p VALUES (500, 2), (1500, 32) \;
INSERT INTO cd_p VALUES (500, 2), (1500, 32) \;
INSERT INTO ca_p VALUES (500, 2), (1500, 32) \;
CREATE TABLE q_p (a int, b int, note text, PRIMARY KEY (a, b)) \;
INSERT INTO q_p SELECT k, k, 'q' FROM generate_series(1, 60) k \;
CREATE TABLE qc_p (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES q_p ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE qn_p (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES q_p ON DELETE SET NULL ON UPDATE SET NULL) \;
CREATE TABLE sc_p (id int PRIMARY KEY, pid int REFERENCES sc_p ON DELETE CASCADE ON UPDATE CASCADE) \;
CREATE TABLE sn_p (id int PRIMARY KEY, pid int REFERENCES sn_p ON DELETE SET NULL) \;
CREATE TABLE sd_p (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES sd_p ON DELETE SET DEFAULT) \;
CREATE TABLE sa_p (id int PRIMARY KEY, pid int REFERENCES sa_p) \;
CREATE TABLE sx_p (id int PRIMARY KEY, pid int DEFAULT 99 REFERENCES sx_p ON DELETE SET DEFAULT) \;
INSERT INTO sx_p (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k \;
INSERT INTO sc_p (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k \;
INSERT INTO sn_p (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k \;
INSERT INTO sd_p (id, pid) SELECT k, NULL::int FROM generate_series(1, 9) k UNION ALL SELECT k, NULL FROM generate_series(31, 39) k \;
INSERT INTO sa_p (id) SELECT k FROM generate_series(1, 9) k UNION ALL SELECT k FROM generate_series(31, 39) k;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['p', 'cc', 'cn', 'cd', 'cx', 'ca', 'cr', 'q', 'qc', 'qn', 'sc', 'sn', 'sd', 'sa', 'sx']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (103, 3) RETURNING id) DELETE FROM p_p WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc VALUES (103, 3) RETURNING id) DELETE FROM p WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (104, 4) RETURNING id) DELETE FROM p_p WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn VALUES (104, 4) RETURNING id) DELETE FROM p WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd_p VALUES (105, 5) RETURNING id) DELETE FROM p_p WHERE id = 5 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd VALUES (105, 5) RETURNING id) DELETE FROM p WHERE id = 5 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cx_p VALUES (106, 6) RETURNING id) DELETE FROM p_p WHERE id = 6 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cx VALUES (106, 6) RETURNING id) DELETE FROM p WHERE id = 6 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca_p VALUES (107, 7) RETURNING id) DELETE FROM p_p WHERE id = 7 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca VALUES (107, 7) RETURNING id) DELETE FROM p WHERE id = 7 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr_p VALUES (108, 8) RETURNING id) DELETE FROM p_p WHERE id = 8 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr VALUES (108, 8) RETURNING id) DELETE FROM p WHERE id = 8 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (109, 9) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc VALUES (109, 9) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (110, 10) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 10 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn VALUES (110, 10) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 10 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd_p VALUES (111, 11) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 11 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd VALUES (111, 11) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 11 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr_p VALUES (112, 12) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 12 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr VALUES (112, 12) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 12 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca_p VALUES (113, 13) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 13 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca VALUES (113, 13) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 13 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cc_p SET pid = 14 WHERE id = 500 RETURNING id) DELETE FROM p_p WHERE id = 14 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cc SET pid = 14 WHERE id = 500 RETURNING id) DELETE FROM p WHERE id = 14 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cn_p SET pid = 15 WHERE id = 500 RETURNING id) DELETE FROM p_p WHERE id = 15 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cn SET pid = 15 WHERE id = 500 RETURNING id) DELETE FROM p WHERE id = 15 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cd_p SET pid = 16 WHERE id = 500 RETURNING id) DELETE FROM p_p WHERE id = 16 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cd SET pid = 16 WHERE id = 500 RETURNING id) DELETE FROM p WHERE id = 16 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE ca_p SET pid = 17 WHERE id = 500 RETURNING id) DELETE FROM p_p WHERE id = 17 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE ca SET pid = 17 WHERE id = 500 RETURNING id) DELETE FROM p WHERE id = 17 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH m AS (MERGE INTO cn_p t USING (VALUES (118, 18)) s(id, pid) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.pid) RETURNING t.id) DELETE FROM p_p WHERE id = 18 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH m AS (MERGE INTO cn t USING (VALUES (118, 18)) s(id, pid) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.pid) RETURNING t.id) DELETE FROM p WHERE id = 18 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (119, 19) RETURNING id) MERGE INTO p_p t USING (VALUES (19)) s(id)
     ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc VALUES (119, 19) RETURNING id) MERGE INTO p t USING (VALUES (19)) s(id)
     ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc_p VALUES (121, 21, 21) RETURNING id) DELETE FROM q_p WHERE a = 21 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc VALUES (121, 21, 21) RETURNING id) DELETE FROM q WHERE a = 21 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qn_p VALUES (122, 22, 22) RETURNING id) DELETE FROM q_p WHERE a = 22 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qn VALUES (122, 22, 22) RETURNING id) DELETE FROM q WHERE a = 22 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc_p VALUES (123, 23, 23) RETURNING id) UPDATE q_p SET b = b + 1000 WHERE a = 23 RETURNING b;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc VALUES (123, 23, 23) RETURNING id) UPDATE q SET b = b + 1000 WHERE a = 23 RETURNING b;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (124, 99) RETURNING id) DELETE FROM p_p WHERE id = 24 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn VALUES (124, 99) RETURNING id) DELETE FROM p WHERE id = 24 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (125, 25), (126, 99) RETURNING id) DELETE FROM p_p WHERE id = 25 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn VALUES (125, 25), (126, 99) RETURNING id) DELETE FROM p WHERE id = 25 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM p_p WHERE id = 26 RETURNING id) INSERT INTO cc_p VALUES (126, 26) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM p WHERE id = 26 RETURNING id) INSERT INTO cc VALUES (126, 26) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc_p VALUES (10, 2) RETURNING id) DELETE FROM sc_p WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc VALUES (10, 2) RETURNING id) DELETE FROM sc WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn_p VALUES (11, 3) RETURNING id) DELETE FROM sn_p WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn VALUES (11, 3) RETURNING id) DELETE FROM sn WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sd_p VALUES (12, 4) RETURNING id) DELETE FROM sd_p WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sd VALUES (12, 4) RETURNING id) DELETE FROM sd WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sa_p VALUES (13, 5) RETURNING id) DELETE FROM sa_p WHERE id = 5 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sa VALUES (13, 5) RETURNING id) DELETE FROM sa WHERE id = 5 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sx_p VALUES (10, 2) RETURNING id) DELETE FROM sx_p WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sx VALUES (10, 2) RETURNING id) DELETE FROM sx WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc_p WHERE id = 6 RETURNING id) INSERT INTO sc_p VALUES (14, 6) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc WHERE id = 6 RETURNING id) INSERT INTO sc VALUES (14, 6) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc_p WHERE id = 7 RETURNING id) INSERT INTO sc_p SELECT 15, id FROM d RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc WHERE id = 7 RETURNING id) INSERT INTO sc SELECT 15, id FROM d RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc_p VALUES (16, 8) RETURNING pid) DELETE FROM sc_p WHERE id IN (SELECT pid FROM i) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc VALUES (16, 8) RETURNING pid) DELETE FROM sc WHERE id IN (SELECT pid FROM i) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sc_p SET pid = 9 WHERE id = 3 RETURNING id) DELETE FROM sc_p WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sc SET pid = 9 WHERE id = 3 RETURNING id) DELETE FROM sc WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sd_p SET pid = 9 WHERE id = 5 RETURNING id) DELETE FROM sd_p WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sd SET pid = 9 WHERE id = 5 RETURNING id) DELETE FROM sd WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn_p VALUES (17, 6), (18, 99) RETURNING id) DELETE FROM sn_p WHERE id = 6 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn VALUES (17, 6), (18, 99) RETURNING id) DELETE FROM sn WHERE id = 6 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sn_p WHERE id = 7) INSERT INTO sn_p VALUES (19, 7) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sn WHERE id = 7) INSERT INTO sn VALUES (19, 7) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (1103, 33) RETURNING id) DELETE FROM p_p WHERE id = 33 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cc VALUES (1103, 33) RETURNING id) DELETE FROM p WHERE id = 33 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (1104, 34) RETURNING id) DELETE FROM p_p WHERE id = 34 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cn VALUES (1104, 34) RETURNING id) DELETE FROM p WHERE id = 34 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd_p VALUES (1105, 35) RETURNING id) DELETE FROM p_p WHERE id = 35 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cd VALUES (1105, 35) RETURNING id) DELETE FROM p WHERE id = 35 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cx_p VALUES (1106, 36) RETURNING id) DELETE FROM p_p WHERE id = 36 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cx VALUES (1106, 36) RETURNING id) DELETE FROM p WHERE id = 36 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca_p VALUES (1107, 37) RETURNING id) DELETE FROM p_p WHERE id = 37 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO ca VALUES (1107, 37) RETURNING id) DELETE FROM p WHERE id = 37 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr_p VALUES (1108, 38) RETURNING id) DELETE FROM p_p WHERE id = 38 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cr VALUES (1108, 38) RETURNING id) DELETE FROM p WHERE id = 38 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (1109, 39) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cc VALUES (1109, 39) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (1110, 40) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 40 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cn VALUES (1110, 40) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 40 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cd_p VALUES (1111, 41) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 41 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cd VALUES (1111, 41) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 41 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cr_p VALUES (1112, 42) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 42 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cr VALUES (1112, 42) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 42 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO ca_p VALUES (1113, 43) RETURNING id) UPDATE p_p SET id = id + 1000 WHERE id = 43 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO ca VALUES (1113, 43) RETURNING id) UPDATE p SET id = id + 1000 WHERE id = 43 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cc_p SET pid = 44 WHERE id = 1500 RETURNING id) DELETE FROM p_p WHERE id = 44 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE cc SET pid = 44 WHERE id = 1500 RETURNING id) DELETE FROM p WHERE id = 44 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cn_p SET pid = 45 WHERE id = 1500 RETURNING id) DELETE FROM p_p WHERE id = 45 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE cn SET pid = 45 WHERE id = 1500 RETURNING id) DELETE FROM p WHERE id = 45 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE cd_p SET pid = 46 WHERE id = 1500 RETURNING id) DELETE FROM p_p WHERE id = 46 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE cd SET pid = 46 WHERE id = 1500 RETURNING id) DELETE FROM p WHERE id = 46 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE ca_p SET pid = 47 WHERE id = 1500 RETURNING id) DELETE FROM p_p WHERE id = 47 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE ca SET pid = 47 WHERE id = 1500 RETURNING id) DELETE FROM p WHERE id = 47 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH m AS (MERGE INTO cn_p t USING (VALUES (1118, 48)) s(id, pid) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.pid) RETURNING t.id) DELETE FROM p_p WHERE id = 48 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH m AS (MERGE INTO cn t USING (VALUES (1118, 48)) s(id, pid) ON t.id = s.id
     WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.pid) RETURNING t.id) DELETE FROM p WHERE id = 48 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cc_p VALUES (1119, 49) RETURNING id) MERGE INTO p_p t USING (VALUES (49)) s(id)
     ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cc VALUES (1119, 49) RETURNING id) MERGE INTO p t USING (VALUES (49)) s(id)
     ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc_p VALUES (1121, 51, 51) RETURNING id) DELETE FROM q_p WHERE a = 51 RETURNING a;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO qc VALUES (1121, 51, 51) RETURNING id) DELETE FROM q WHERE a = 51 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qn_p VALUES (1122, 52, 52) RETURNING id) DELETE FROM q_p WHERE a = 52 RETURNING a;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO qn VALUES (1122, 52, 52) RETURNING id) DELETE FROM q WHERE a = 52 RETURNING a;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO qc_p VALUES (1123, 53, 53) RETURNING id) UPDATE q_p SET b = b + 1000 WHERE a = 53 RETURNING b;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO qc VALUES (1123, 53, 53) RETURNING id) UPDATE q SET b = b + 1000 WHERE a = 53 RETURNING b;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (1124, 99) RETURNING id) DELETE FROM p_p WHERE id = 54 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cn VALUES (1124, 99) RETURNING id) DELETE FROM p WHERE id = 54 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO cn_p VALUES (1125, 55), (1126, 99) RETURNING id) DELETE FROM p_p WHERE id = 55 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO cn VALUES (1125, 55), (1126, 99) RETURNING id) DELETE FROM p WHERE id = 55 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM p_p WHERE id = 56 RETURNING id) INSERT INTO cc_p VALUES (1126, 56) RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM p WHERE id = 56 RETURNING id) INSERT INTO cc VALUES (1126, 56) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc_p VALUES (1040, 32) RETURNING id) DELETE FROM sc_p WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sc VALUES (1040, 32) RETURNING id) DELETE FROM sc WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn_p VALUES (1041, 33) RETURNING id) DELETE FROM sn_p WHERE id = 33 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sn VALUES (1041, 33) RETURNING id) DELETE FROM sn WHERE id = 33 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sd_p VALUES (1042, 34) RETURNING id) DELETE FROM sd_p WHERE id = 34 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sd VALUES (1042, 34) RETURNING id) DELETE FROM sd WHERE id = 34 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sa_p VALUES (1043, 35) RETURNING id) DELETE FROM sa_p WHERE id = 35 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sa VALUES (1043, 35) RETURNING id) DELETE FROM sa WHERE id = 35 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sx_p VALUES (1040, 32) RETURNING id) DELETE FROM sx_p WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sx VALUES (1040, 32) RETURNING id) DELETE FROM sx WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc_p WHERE id = 36 RETURNING id) INSERT INTO sc_p VALUES (1044, 36) RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM sc WHERE id = 36 RETURNING id) INSERT INTO sc VALUES (1044, 36) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sc_p WHERE id = 37 RETURNING id) INSERT INTO sc_p SELECT 1045, id FROM d RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM sc WHERE id = 37 RETURNING id) INSERT INTO sc SELECT 1045, id FROM d RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sc_p VALUES (1046, 38) RETURNING pid) DELETE FROM sc_p WHERE id IN (SELECT pid FROM i) RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sc VALUES (1046, 38) RETURNING pid) DELETE FROM sc WHERE id IN (SELECT pid FROM i) RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sc_p SET pid = 39 WHERE id = 33 RETURNING id) DELETE FROM sc_p WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE sc SET pid = 39 WHERE id = 33 RETURNING id) DELETE FROM sc WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH u AS (UPDATE sd_p SET pid = 39 WHERE id = 35 RETURNING id) DELETE FROM sd_p WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH u AS (UPDATE sd SET pid = 39 WHERE id = 35 RETURNING id) DELETE FROM sd WHERE id = 39 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH i AS (INSERT INTO sn_p VALUES (1047, 36), (1048, 99) RETURNING id) DELETE FROM sn_p WHERE id = 36 RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO sn VALUES (1047, 36), (1048, 99) RETURNING id) DELETE FROM sn WHERE id = 36 RETURNING id;
\c
SET rowbranch.branch = 'main';
WITH d AS (DELETE FROM sn_p WHERE id = 37) INSERT INTO sn_p VALUES (1049, 37) RETURNING id;
\c
SET rowbranch.branch = 'f';
WITH d AS (DELETE FROM sn WHERE id = 37) INSERT INTO sn VALUES (1049, 37) RETURNING id;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn_p r WHERE id < 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p r WHERE id % 1000 <= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p_p r WHERE id % 1000 <= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q r WHERE a <= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q_p r WHERE a <= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc_p r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn_p r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd_p r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa_p r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx_p r WHERE id % 1000 < 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn r WHERE id >= 1000;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn_p r WHERE id >= 1000;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p_p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q r WHERE a >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q_p r WHERE a >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc_p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn_p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd_p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa_p r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx r WHERE id % 1000 >= 30;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx_p r WHERE id % 1000 >= 30;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM p_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM q_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qc_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM qn_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cc_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cn_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cd_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cx_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM ca_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM cr_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sc_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sn_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sd_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sa_p r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx r WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(r::text, ',' ORDER BY r::text), 'none') FROM sx_p r WHERE true;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_inserted_in_with;
