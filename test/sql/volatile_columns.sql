\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE gear (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO gear SELECT k, 'v' || k, k FROM generate_series(1, 12) k;
CREATE SEQUENCE extra_seq START WITH 5000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('gear');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE gear SET val = 'f2' WHERE id = 2;
DELETE FROM gear WHERE id = 3;
INSERT INTO gear VALUES (101, 'f new', 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE gear SET val = 'g4' WHERE id = 4;
INSERT INTO gear VALUES (201, 'g new', 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gear SET val = 'm2' WHERE id = 2;
UPDATE gear SET val = 'm5' WHERE id = 5;
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN u uuid DEFAULT gen_random_uuid();
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN r float8 NOT NULL DEFAULT random();
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN ts timestamptz DEFAULT clock_timestamp();
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN s serial;
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN bs bigserial UNIQUE;
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN i int GENERATED ALWAYS AS IDENTITY;
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN i2 bigint GENERATED BY DEFAULT AS IDENTITY (START WITH 1000);
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE gear ADD COLUMN nv int DEFAULT nextval('extra_seq');
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO gear (id, val) VALUES (300, 'late'), (310, 'late') RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO gear (id, val) VALUES (301, 'late'), (311, 'late') RETURNING id;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO gear (id, val) VALUES (302, 'late'), (312, 'late') RETURNING id;
\o
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO gear (id, val, i) VALUES (400, 'given', 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO gear (id, val, i) VALUES (400, 'given', 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO gear (id, val, i) VALUES (400, 'given', 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gear SET i = 7 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE gear SET i = 7 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE gear SET i = 7 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE gear SET bs = (SELECT min(bs) FROM gear) WHERE id = (SELECT max(id) FROM gear);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE gear SET bs = (SELECT min(bs) FROM gear) WHERE id = (SELECT max(id) FROM gear);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE gear SET bs = (SELECT min(bs) FROM gear) WHERE id = (SELECT max(id) FROM gear);
\o
\c
SET client_min_messages = warning;
SELECT pg_get_serial_sequence('gear', 's') IS NOT NULL;
\c
SET client_min_messages = warning;
SELECT pg_get_serial_sequence('gear', 'i') IS NOT NULL;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'm';
INSERT INTO gear (id, val) VALUES (500, 'm new');
UPDATE gear SET val = 'm7' WHERE id = 7;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('m');
\o
\c
SET client_min_messages = warning;
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(u), count(DISTINCT u) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(r), count(DISTINCT r) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(ts) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(s), count(DISTINCT s) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(bs), count(DISTINCT bs) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i), count(DISTINCT i) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(i2), count(DISTINCT i2) FROM gear;
\c
SET client_min_messages = warning;
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*), count(nv), count(DISTINCT nv) FROM gear;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('f');
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('g');
\c
SET client_min_messages = warning;
DROP TABLE gear;
DROP SEQUENCE IF EXISTS extra_seq, gear_s_seq, gear_bs_seq, gear_i_seq, gear_i2_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
