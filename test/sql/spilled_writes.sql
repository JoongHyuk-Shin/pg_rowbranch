\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k, 'n' || k FROM generate_series(1, 30000) k;
CREATE TABLE twin (id int PRIMARY KEY, note text);
INSERT INTO twin SELECT k, 'n' || k FROM generate_series(1, 30000) k;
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
INSERT INTO twin SELECT k, 'm' || k FROM generate_series(100001, 180001) k;
\c
INSERT INTO shop SELECT k, 'm' || k FROM generate_series(100001, 180001) k;
\c
SET client_min_messages = warning;
INSERT INTO twin SELECT k, 'f' || k FROM generate_series(200001, 280001) k;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop SELECT k, 'f' || k FROM generate_series(200001, 280001) k;
\c
SET client_min_messages = warning;
BEGIN; INSERT INTO twin SELECT k, 'r' || k FROM generate_series(400001, 480001) k; ROLLBACK;
\c
BEGIN; INSERT INTO shop SELECT k, 'r' || k FROM generate_series(400001, 480001) k; ROLLBACK;
\c
SET client_min_messages = warning;
SET work_mem = '64kB'; UPDATE twin SET note = note || '!' WHERE id <= 15000;
\c
SET rowbranch.branch = 'f';
SET work_mem = '64kB'; UPDATE shop SET note = note || '!' WHERE id <= 15000;
\c
SET client_min_messages = warning;
SET work_mem = '64kB'; INSERT INTO twin SELECT k, 's' || k FROM generate_series(300001, 320000) k;
\c
SET work_mem = '64kB'; INSERT INTO shop SELECT k, 's' || k FROM generate_series(300001, 320000) k;
\c
SET client_min_messages = warning;
SET work_mem = '64kB'; DELETE FROM twin WHERE id BETWEEN 200001 AND 220000;
\c
SET rowbranch.branch = 'f';
SET work_mem = '64kB'; DELETE FROM shop WHERE id BETWEEN 200001 AND 220000;
\c
SET client_min_messages = warning;
SELECT count(*), sum(length(note)) FROM twin WHERE id BETWEEN 100001 AND 180001 OR id > 300000;
\c
SELECT count(*), sum(length(note)) FROM shop WHERE id BETWEEN 100001 AND 180001 OR id > 300000;
\c
SET client_min_messages = warning;
SELECT count(*), sum(length(note)) FROM twin WHERE id <= 15000 OR id BETWEEN 200001 AND 280001;
\c
SET rowbranch.branch = 'f';
SELECT count(*), sum(length(note)) FROM shop WHERE id <= 15000 OR id BETWEEN 200001 AND 280001;
\c
SET client_min_messages = warning;
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
