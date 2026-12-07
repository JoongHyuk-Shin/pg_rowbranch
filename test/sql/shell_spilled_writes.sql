\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
SET work_mem = '64kB';
DROP DATABASE IF EXISTS rb_spilled_writes;
CREATE DATABASE rb_spilled_writes;
\c rb_spilled_writes :"boot"
SET client_min_messages = warning;
\o /dev/null
SET work_mem = '64kB';
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION count_rows() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE USING ERRCODE = 'P' || lpad((SELECT count(*) / 1000 FROM new_rows)::text, 4, '0'); RETURN NULL; END $$;
CREATE FUNCTION keep_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NULL; END $$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET work_mem = '64kB';
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 30000) k;
CREATE TABLE shop_log (id int PRIMARY KEY, note text);
INSERT INTO shop_log SELECT k, 'n' || k FROM generate_series(1, 20000) k;
CREATE TRIGGER r AFTER INSERT OR UPDATE ON shop_log FOR EACH ROW EXECUTE FUNCTION keep_row();
CREATE TRIGGER s_ins AFTER INSERT ON shop_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows();
CREATE TRIGGER s_upd AFTER UPDATE ON shop_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET work_mem = '64kB';
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 30000) k;
CREATE TABLE twin_log (id int PRIMARY KEY, note text);
INSERT INTO twin_log SELECT k, 'n' || k FROM generate_series(1, 20000) k;
CREATE TRIGGER r AFTER INSERT OR UPDATE ON twin_log FOR EACH ROW EXECUTE FUNCTION keep_row();
CREATE TRIGGER s_ins AFTER INSERT ON twin_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows();
CREATE TRIGGER s_upd AFTER UPDATE ON twin_log REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION count_rows();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET work_mem = '64kB';
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_log');
SELECT rowbranch.create_branch('f');
\o
\c
SET work_mem = '64kB';
INSERT INTO twin SELECT k, 'm' || k FROM generate_series(100001, 120000) k;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
INSERT INTO shop SELECT k, 'm' || k FROM generate_series(100001, 120000) k;
\c
SET work_mem = '64kB';
INSERT INTO twin SELECT k, 'f' || k FROM generate_series(200001, 220000) k;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
INSERT INTO shop SELECT k, 'f' || k FROM generate_series(200001, 220000) k;
\c
SET work_mem = '64kB';
BEGIN; INSERT INTO twin SELECT k, 'r' || k FROM generate_series(400001, 420000) k; ROLLBACK;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shop SELECT k, 'r' || k FROM generate_series(400001, 420000) k; ROLLBACK;
\c
SET work_mem = '64kB';
COPY twin FROM PROGRAM 'seq 1000001 1100000 | sed "s/$/,c/"' (FORMAT csv);
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
COPY shop FROM PROGRAM 'seq 1000001 1100000 | sed "s/$/,c/"' (FORMAT csv);
\c
SET work_mem = '64kB';
COPY twin FROM PROGRAM 'seq 120001 140000 | sed "s/$/,c/"' (FORMAT csv);
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
COPY shop FROM PROGRAM 'seq 120001 140000 | sed "s/$/,c/"' (FORMAT csv);
\c
SET work_mem = '64kB';
COPY twin FROM PROGRAM 'seq 420001 440000 | sed "s/$/,c/"; echo 1,taken' (FORMAT csv);
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
COPY shop FROM PROGRAM 'seq 420001 440000 | sed "s/$/,c/"; echo 1,taken' (FORMAT csv);
\c
SET work_mem = '64kB';
UPDATE twin SET note = note || '+' WHERE id <= 10000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
UPDATE shop SET note = note || '+' WHERE id <= 10000;
\c
SET work_mem = '64kB';
UPDATE twin SET note = note || '-' WHERE id > 20000 AND id <= 30000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
UPDATE shop SET note = note || '-' WHERE id > 20000 AND id <= 30000;
\c
SET work_mem = '64kB';
UPDATE twin SET id = id + 10000000 WHERE id > 1000000 AND id <= 1010000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
UPDATE shop SET id = id + 10000000 WHERE id > 1000000 AND id <= 1010000;
\c
SET work_mem = '64kB';
DELETE FROM twin WHERE id > 100000 AND id <= 110000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE id > 100000 AND id <= 110000;
\c
SET work_mem = '64kB';
DELETE FROM twin WHERE id > 200000 AND id <= 210000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id > 200000 AND id <= 210000;
\c
SET work_mem = '64kB';
INSERT INTO twin SELECT k, 'u' || k FROM generate_series(1060001, 1140000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note || twin.note;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
INSERT INTO shop SELECT k, 'u' || k FROM generate_series(1060001, 1140000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note || shop.note;
\c
SET work_mem = '64kB';
INSERT INTO twin SELECT k, 'u' || k FROM generate_series(130001, 150000) k ON CONFLICT DO NOTHING;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
INSERT INTO shop SELECT k, 'u' || k FROM generate_series(130001, 150000) k ON CONFLICT DO NOTHING;
\c
SET work_mem = '64kB';
WITH i AS (INSERT INTO twin SELECT k, 'w' FROM generate_series(500001, 510000) k RETURNING id) SELECT count(*) FROM i;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
WITH i AS (INSERT INTO shop SELECT k, 'w' FROM generate_series(500001, 510000) k RETURNING id) SELECT count(*) FROM i;
\c
SET work_mem = '64kB';
BEGIN; SAVEPOINT s;
  INSERT INTO twin SELECT k, 'x' FROM generate_series(150001, 170000) k UNION ALL SELECT 1, 'taken'; ROLLBACK TO s;
  INSERT INTO twin SELECT k, 'y' FROM generate_series(150001, 170000) k; RELEASE s; COMMIT;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
BEGIN; SAVEPOINT s;
  INSERT INTO shop SELECT k, 'x' FROM generate_series(150001, 170000) k UNION ALL SELECT 1, 'taken'; ROLLBACK TO s;
  INSERT INTO shop SELECT k, 'y' FROM generate_series(150001, 170000) k; RELEASE s; COMMIT;
\c
SET work_mem = '64kB';
DO $$ BEGIN
  BEGIN INSERT INTO twin SELECT k, 'x' FROM generate_series(520001, 540000) k UNION ALL SELECT 1, 'taken'; EXCEPTION WHEN unique_violation THEN NULL; END;
  INSERT INTO twin SELECT k, 'z' FROM generate_series(520001, 540000) k; END $$;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
DO $$ BEGIN
  BEGIN INSERT INTO shop SELECT k, 'x' FROM generate_series(520001, 540000) k UNION ALL SELECT 1, 'taken'; EXCEPTION WHEN unique_violation THEN NULL; END;
  INSERT INTO shop SELECT k, 'z' FROM generate_series(520001, 540000) k; END $$;
\c
SET work_mem = '64kB';
DO $$ BEGIN UPDATE twin SET note = (1 / (id - 29999))::text WHERE id > 20000 AND id <= 30000;
  EXCEPTION WHEN division_by_zero THEN NULL; END $$;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
DO $$ BEGIN UPDATE shop SET note = (1 / (id - 29999))::text WHERE id > 20000 AND id <= 30000;
  EXCEPTION WHEN division_by_zero THEN NULL; END $$;
\c
SET work_mem = '64kB';
DO $$ DECLARE r record; BEGIN
  FOR r IN INSERT INTO twin SELECT k, 'l' FROM generate_series(550001, 570000) k RETURNING id LOOP EXIT; END LOOP; END $$;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
DO $$ DECLARE r record; BEGIN
  FOR r IN INSERT INTO shop SELECT k, 'l' FROM generate_series(550001, 570000) k RETURNING id LOOP EXIT; END LOOP; END $$;
\c
SET work_mem = '64kB';
BEGIN; DECLARE c CURSOR FOR SELECT id FROM twin WHERE id > 500000 AND id <= 510000 ORDER BY note, id; FETCH 1 FROM c; CLOSE c; COMMIT;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
BEGIN; DECLARE c CURSOR FOR SELECT id FROM shop WHERE id > 500000 AND id <= 510000 ORDER BY note, id; FETCH 1 FROM c; CLOSE c; COMMIT;
\c
SET work_mem = '64kB';
BEGIN; DECLARE c CURSOR FOR SELECT count(*) OVER () FROM (SELECT id FROM twin WHERE id > 500000 AND id <= 510000 FOR UPDATE) s; FETCH 1 FROM c; CLOSE c; COMMIT;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
BEGIN; DECLARE c CURSOR FOR SELECT count(*) OVER () FROM (SELECT id FROM shop WHERE id > 500000 AND id <= 510000 FOR UPDATE) s; FETCH 1 FROM c; CLOSE c; COMMIT;
\c
SET work_mem = '64kB';
BEGIN; INSERT INTO twin SELECT k + 600000, set_config('session_replication_role', CASE k WHEN 20000 THEN 'replica' ELSE 'origin' END, true) FROM generate_series(1, 20000) k; ROLLBACK;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shop SELECT k + 600000, set_config('session_replication_role', CASE k WHEN 20000 THEN 'replica' ELSE 'origin' END, true) FROM generate_series(1, 20000) k; ROLLBACK;
\c
SET work_mem = '64kB';
BEGIN; INSERT INTO twin SELECT k + 600000, set_config('session_replication_role', CASE k WHEN 20000 THEN 'replica' ELSE 'origin' END, true) FROM generate_series(1, 20000) k; ROLLBACK;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shop SELECT k + 600000, set_config('session_replication_role', CASE k WHEN 20000 THEN 'replica' ELSE 'origin' END, true) FROM generate_series(1, 20000) k; ROLLBACK;
\c
SET work_mem = '64kB';
BEGIN; UPDATE twin_log SET note = set_config('session_replication_role', CASE id WHEN 20000 THEN 'replica' ELSE 'origin' END, true) WHERE id <= 20000; ROLLBACK;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
BEGIN; UPDATE shop_log SET note = set_config('session_replication_role', CASE id WHEN 20000 THEN 'replica' ELSE 'origin' END, true) WHERE id <= 20000; ROLLBACK;
\c
SET work_mem = '64kB';
INSERT INTO twin_log SELECT k, 'm' FROM generate_series(100001, 112000) k;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'main';
INSERT INTO shop_log SELECT k, 'm' FROM generate_series(100001, 112000) k;
\c
SET work_mem = '64kB';
UPDATE twin_log SET note = note || '+' WHERE id <= 9000;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
UPDATE shop_log SET note = note || '+' WHERE id <= 9000;
\c
SET work_mem = '64kB';
INSERT INTO twin_log SELECT k, 'u' FROM generate_series(5001, 14000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note;
\c
SET work_mem = '64kB';
SET rowbranch.branch = 'f';
INSERT INTO shop_log SELECT k, 'u' FROM generate_series(5001, 14000) k ON CONFLICT (id) DO UPDATE SET note = EXCLUDED.note;
\c
SET work_mem = '64kB';
SELECT rowbranch.merge('f') > 80000;
\c
SET work_mem = '64kB';
SELECT count(*), sum(id::bigint), md5(string_agg(note, ',' ORDER BY id)) FROM shop;
\c
SET work_mem = '64kB';
SELECT count(*), sum(id::bigint), md5(string_agg(note, ',' ORDER BY id)) FROM twin;
\c
SET work_mem = '64kB';
SELECT count(*), sum(id::bigint), md5(string_agg(note, ',' ORDER BY id)) FROM shop_log;
\c
SET work_mem = '64kB';
SELECT count(*), sum(id::bigint), md5(string_agg(note, ',' ORDER BY id)) FROM twin_log;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_spilled_writes;
