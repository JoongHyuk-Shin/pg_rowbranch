\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_main (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO jobs_on_main SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE jobs (id int PRIMARY KEY, val text NOT NULL, n int);
INSERT INTO jobs SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('jobs');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_f (id int PRIMARY KEY, val text NOT NULL, n int);
SET session_replication_role = replica;
INSERT INTO jobs_on_f SELECT * FROM jobs_on_main;
CREATE TABLE jobs_on_base_of_f AS SELECT * FROM jobs_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_g (id int PRIMARY KEY, val text NOT NULL, n int);
SET session_replication_role = replica;
INSERT INTO jobs_on_g SELECT * FROM jobs_on_main;
CREATE TABLE jobs_on_base_of_g AS SELECT * FROM jobs_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE jobs_on_f SET val = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE jobs SET val = 'f2' WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM jobs_on_f WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM jobs WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
COPY jobs_on_main (id, val, n) FROM STDIN;
20	copied	1
21	copied	\N
\.
SELECT id, val, n FROM jobs_on_main WHERE id >= 20 ORDER BY id;
\c
SET client_min_messages = warning;
COPY jobs (id, val, n) FROM STDIN;
20	copied	1
21	copied	\N
\.
SELECT id, val, n FROM jobs WHERE id >= 20 ORDER BY id;
\c
SET client_min_messages = warning;
COPY jobs_on_main FROM STDIN (FORMAT csv, HEADER);
id,val,n
22,"quoted, text",3
\.
SELECT val FROM jobs_on_main WHERE id = 22;
\c
SET client_min_messages = warning;
COPY jobs FROM STDIN (FORMAT csv, HEADER);
id,val,n
22,"quoted, text",3
\.
SELECT val FROM jobs WHERE id = 22;
\c
SET client_min_messages = warning;
COPY jobs_on_main FROM STDIN WHERE id > 23;
23	skipped	1
24	kept	1
\.
SELECT count(*) FROM jobs_on_main;
\c
SET client_min_messages = warning;
COPY jobs FROM STDIN WHERE id > 23;
23	skipped	1
24	kept	1
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_main FROM STDIN;
25	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
COPY jobs FROM STDIN;
25	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_main WHERE id = 25;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs WHERE id = 25;
\c
SET client_min_messages = warning;
COPY jobs_on_main (id, val) FROM STDIN (ON_ERROR ignore);
26	ok
bad	x
\.
SELECT count(*) FROM jobs_on_main;
\c
SET client_min_messages = warning;
COPY jobs (id, val) FROM STDIN (ON_ERROR ignore);
26	ok
bad	x
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_main (id, n) FROM STDIN;
27	1
\.
\c
SET client_min_messages = warning;
COPY jobs (id, n) FROM STDIN;
27	1
\.
\c
SET client_min_messages = warning;
BEGIN;
COPY jobs_on_main FROM STDIN;
28	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs_on_main WHERE id = 28;
\c
SET client_min_messages = warning;
BEGIN;
COPY jobs FROM STDIN;
28	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs WHERE id = 28;
\c
SET client_min_messages = warning;
COPY jobs_on_main TO STDOUT;
\c
SET client_min_messages = warning;
COPY jobs TO STDOUT;
\c
SET client_min_messages = warning;
COPY (SELECT id, val FROM jobs_on_main WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
COPY (SELECT id, val FROM jobs WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
COPY jobs_on_f (id, val, n) FROM STDIN;
30	copied	1
31	copied	\N
\.
SELECT id, val, n FROM jobs_on_f WHERE id >= 30 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs (id, val, n) FROM STDIN;
30	copied	1
31	copied	\N
\.
SELECT id, val, n FROM jobs WHERE id >= 30 ORDER BY id;
\c
SET client_min_messages = warning;
COPY jobs_on_f FROM STDIN (FORMAT csv, HEADER);
id,val,n
32,"quoted, text",3
\.
SELECT val FROM jobs_on_f WHERE id = 32;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs FROM STDIN (FORMAT csv, HEADER);
id,val,n
32,"quoted, text",3
\.
SELECT val FROM jobs WHERE id = 32;
\c
SET client_min_messages = warning;
COPY jobs_on_f FROM STDIN WHERE id > 33;
33	skipped	1
34	kept	1
\.
SELECT count(*) FROM jobs_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs FROM STDIN WHERE id > 33;
33	skipped	1
34	kept	1
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_f FROM STDIN;
35	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs FROM STDIN;
35	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_f WHERE id = 35;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM jobs WHERE id = 35;
\c
SET client_min_messages = warning;
COPY jobs_on_f (id, val) FROM STDIN (ON_ERROR ignore);
36	ok
bad	x
\.
SELECT count(*) FROM jobs_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs (id, val) FROM STDIN (ON_ERROR ignore);
36	ok
bad	x
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_f (id, n) FROM STDIN;
37	1
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY jobs (id, n) FROM STDIN;
37	1
\.
\c
SET client_min_messages = warning;
BEGIN;
COPY jobs_on_f FROM STDIN;
38	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs_on_f WHERE id = 38;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
COPY jobs FROM STDIN;
38	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs WHERE id = 38;
\c
SET client_min_messages = warning;
COPY jobs_on_f TO STDOUT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
\o | LC_ALL=C sort
COPY jobs TO STDOUT;
\o
\c
SET client_min_messages = warning;
COPY (SELECT id, val FROM jobs_on_f WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY (SELECT id, val FROM jobs WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
COPY jobs_on_g (id, val, n) FROM STDIN;
40	copied	1
41	copied	\N
\.
SELECT id, val, n FROM jobs_on_g WHERE id >= 40 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs (id, val, n) FROM STDIN;
40	copied	1
41	copied	\N
\.
SELECT id, val, n FROM jobs WHERE id >= 40 ORDER BY id;
\c
SET client_min_messages = warning;
COPY jobs_on_g FROM STDIN (FORMAT csv, HEADER);
id,val,n
42,"quoted, text",3
\.
SELECT val FROM jobs_on_g WHERE id = 42;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs FROM STDIN (FORMAT csv, HEADER);
id,val,n
42,"quoted, text",3
\.
SELECT val FROM jobs WHERE id = 42;
\c
SET client_min_messages = warning;
COPY jobs_on_g FROM STDIN WHERE id > 43;
43	skipped	1
44	kept	1
\.
SELECT count(*) FROM jobs_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs FROM STDIN WHERE id > 43;
43	skipped	1
44	kept	1
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_g FROM STDIN;
45	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs FROM STDIN;
45	fine	1
1	dup	1
\.
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_g WHERE id = 45;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM jobs WHERE id = 45;
\c
SET client_min_messages = warning;
COPY jobs_on_g (id, val) FROM STDIN (ON_ERROR ignore);
46	ok
bad	x
\.
SELECT count(*) FROM jobs_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs (id, val) FROM STDIN (ON_ERROR ignore);
46	ok
bad	x
\.
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
COPY jobs_on_g (id, n) FROM STDIN;
47	1
\.
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs (id, n) FROM STDIN;
47	1
\.
\c
SET client_min_messages = warning;
BEGIN;
COPY jobs_on_g FROM STDIN;
48	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs_on_g WHERE id = 48;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN;
COPY jobs FROM STDIN;
48	rolled back	1
\.
ROLLBACK;
SELECT count(*) FROM jobs WHERE id = 48;
\c
SET client_min_messages = warning;
COPY jobs_on_g TO STDOUT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY jobs TO STDOUT;
\c
SET client_min_messages = warning;
COPY (SELECT id, val FROM jobs_on_g WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
COPY (SELECT id, val FROM jobs WHERE id < 3 ORDER BY id) TO STDOUT (FORMAT csv);
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_f b FULL JOIN jobs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_g b FULL JOIN jobs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_m (id int PRIMARY KEY, val text NOT NULL, n int);
SET session_replication_role = replica;
INSERT INTO jobs_on_m SELECT * FROM jobs_on_main;
CREATE TABLE jobs_on_base_of_m AS SELECT * FROM jobs_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
COPY jobs_on_m (id, val, n) FROM STDIN;
50	copied	1
51	copied	\N
\.
SELECT id, val, n FROM jobs_on_m WHERE id >= 50 ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
COPY jobs (id, val, n) FROM STDIN;
50	copied	1
51	copied	\N
\.
SELECT id, val, n FROM jobs WHERE id >= 50 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_m b FULL JOIN jobs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_jobs AS SELECT coalesce(b.id, o.id) AS id FROM jobs_on_m b FULL JOIN jobs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM jobs_on_main WHERE id IN (SELECT id FROM moved_jobs);
INSERT INTO jobs_on_main SELECT * FROM jobs_on_m WHERE id IN (SELECT id FROM moved_jobs);
DELETE FROM jobs_on_m;
DELETE FROM jobs_on_base_of_m;
INSERT INTO jobs_on_m SELECT * FROM jobs_on_main;
INSERT INTO jobs_on_base_of_m SELECT * FROM jobs_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM jobs_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM jobs r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_f b FULL JOIN jobs_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_g b FULL JOIN jobs_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_m b FULL JOIN jobs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE jobs_on_main, jobs, jobs_on_f, jobs_on_base_of_f, jobs_on_g, jobs_on_base_of_g, jobs_on_m, jobs_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
