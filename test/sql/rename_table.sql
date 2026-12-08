\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_main (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE SCHEMA IF NOT EXISTS other;
INSERT INTO jobs_on_main SELECT k, 'v' || k, k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE jobs (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE SCHEMA IF NOT EXISTS other;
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
CREATE SCHEMA IF NOT EXISTS other;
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
CREATE SCHEMA IF NOT EXISTS other;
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
DELETE FROM jobs_on_g WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM jobs WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE jobs_on_main RENAME TO tasks_on_main;
ALTER TABLE jobs_on_f RENAME TO tasks_on_f;
ALTER TABLE jobs_on_g RENAME TO tasks_on_g;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE jobs RENAME TO tasks;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE jobs_on_main RENAME TO tasks_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE jobs RENAME TO tasks;
\o
\c
SET client_min_messages = warning;
SELECT id, val, n FROM tasks_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, n FROM tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_main;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_main VALUES (10, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tasks VALUES (10, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE tasks_on_main SET val = val || '!' WHERE id IN (1, 10) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE tasks SET val = val || '!' WHERE id IN (1, 10) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_main VALUES (10, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO tasks VALUES (10, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_main VALUES (11, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO tasks VALUES (11, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM tasks_on_main WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM tasks_on_main WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SELECT id FROM tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE tasks_on_main t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, n FROM tasks_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, n FROM tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_f VALUES (20, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tasks VALUES (20, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE tasks_on_f SET val = val || '!' WHERE id IN (1, 20) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE tasks SET val = val || '!' WHERE id IN (1, 20) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_f VALUES (20, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tasks VALUES (20, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_f VALUES (21, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tasks VALUES (21, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM tasks_on_f WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM tasks_on_f WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id FROM tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE tasks_on_f t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, n FROM tasks_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val, n FROM tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_g VALUES (30, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO tasks VALUES (30, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE tasks_on_g SET val = val || '!' WHERE id IN (1, 30) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE tasks SET val = val || '!' WHERE id IN (1, 30) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_g VALUES (30, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO tasks VALUES (30, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO tasks_on_g VALUES (31, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_g_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO tasks VALUES (31, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM tasks_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM tasks_on_g WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id FROM tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE tasks_on_g t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE INDEX tasks_on_main_n ON tasks_on_main (n);
CREATE INDEX tasks_on_f_n ON tasks_on_f (n);
CREATE INDEX tasks_on_g_n ON tasks_on_g (n);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE INDEX tasks_n ON tasks (n);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE tasks_on_main ADD CONSTRAINT n_not_negative CHECK (n >= 0);
ALTER TABLE tasks_on_f ADD CONSTRAINT n_not_negative CHECK (n >= 0);
ALTER TABLE tasks_on_g ADD CONSTRAINT n_not_negative CHECK (n >= 0);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE tasks ADD CONSTRAINT n_not_negative CHECK (n >= 0);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE tasks_on_main SET SCHEMA other;
ALTER TABLE tasks_on_f SET SCHEMA other;
ALTER TABLE tasks_on_g SET SCHEMA other;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE tasks SET SCHEMA other;
\o
\c
SET client_min_messages = warning;
SELECT id, val, n FROM other.tasks_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, n FROM other.tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_main;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_main VALUES (40, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks VALUES (40, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_main SET val = val || '!' WHERE id IN (1, 40) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE other.tasks SET val = val || '!' WHERE id IN (1, 40) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_main VALUES (40, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks VALUES (40, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_main VALUES (41, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks VALUES (41, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM other.tasks_on_main WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM other.tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM other.tasks_on_main WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SELECT id FROM other.tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_main t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE other.tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT count(*) FROM tasks_on_main;
\c
SET client_min_messages = warning;
SELECT count(*) FROM tasks;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_main VALUES (45, 'neg', -1);
\c
SET client_min_messages = warning;
INSERT INTO other.tasks VALUES (45, 'neg', -1);
\c
SET client_min_messages = warning;
SELECT id, val, n FROM other.tasks_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, n FROM other.tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_f VALUES (50, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO other.tasks VALUES (50, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_f SET val = val || '!' WHERE id IN (1, 50) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE other.tasks SET val = val || '!' WHERE id IN (1, 50) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_f VALUES (50, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO other.tasks VALUES (50, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_f VALUES (51, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO other.tasks VALUES (51, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM other.tasks_on_f WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM other.tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM other.tasks_on_f WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id FROM other.tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_f t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE other.tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT count(*) FROM tasks_on_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM tasks;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_f VALUES (55, 'neg', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO other.tasks VALUES (55, 'neg', -1);
\c
SET client_min_messages = warning;
SELECT id, val, n FROM other.tasks_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val, n FROM other.tasks ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM jobs_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM jobs;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_g VALUES (60, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO other.tasks VALUES (60, 'new', 1) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_g SET val = val || '!' WHERE id IN (1, 60) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE other.tasks SET val = val || '!' WHERE id IN (1, 60) RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_g VALUES (60, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO other.tasks VALUES (60, 'x', 1) ON CONFLICT (id) DO UPDATE SET n = 99 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_g VALUES (61, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_on_g_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO other.tasks VALUES (61, 'x', 1) ON CONFLICT ON CONSTRAINT jobs_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM other.tasks_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM other.tasks WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SELECT id FROM other.tasks_on_g WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id FROM other.tasks WHERE id = 7 FOR UPDATE;
\c
SET client_min_messages = warning;
UPDATE other.tasks_on_g t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE other.tasks t SET n = t.n + 1 FROM (VALUES (4), (5)) s(id) WHERE t.id = s.id RETURNING t.id, t.n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT count(*) FROM tasks_on_g;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT count(*) FROM tasks;
\c
SET client_min_messages = warning;
INSERT INTO other.tasks_on_g VALUES (65, 'neg', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO other.tasks VALUES (65, 'neg', -1);
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE other.tasks_on_main RENAME TO jobs_on_main;
ALTER TABLE other.tasks_on_f RENAME TO jobs_on_f;
ALTER TABLE other.tasks_on_g RENAME TO jobs_on_g;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE other.tasks RENAME TO jobs;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE other.jobs_on_main SET SCHEMA public;
ALTER TABLE other.jobs_on_f SET SCHEMA public;
ALTER TABLE other.jobs_on_g SET SCHEMA public;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE other.jobs SET SCHEMA public;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
DROP INDEX tasks_on_main_n;
DROP INDEX tasks_on_f_n;
DROP INDEX tasks_on_g_n;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX tasks_n;
\o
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
CREATE TABLE jobs_on_k (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE SCHEMA IF NOT EXISTS other;
ALTER TABLE jobs_on_k RENAME TO tasks_on_k;
CREATE INDEX tasks_on_k_n ON tasks_on_k (n);
ALTER TABLE tasks_on_k ADD CONSTRAINT n_not_negative CHECK (n >= 0);
ALTER TABLE tasks_on_k SET SCHEMA other;
ALTER TABLE other.tasks_on_k RENAME TO jobs_on_k;
ALTER TABLE other.jobs_on_k SET SCHEMA public;
DROP INDEX tasks_on_k_n;
SET session_replication_role = replica;
INSERT INTO jobs_on_k SELECT * FROM jobs_on_f;
CREATE TABLE jobs_on_base_of_k AS SELECT * FROM jobs_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
UPDATE jobs_on_k SET val = 'k' WHERE id IN (1, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE jobs SET val = 'k' WHERE id IN (1, 20) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO jobs_on_k VALUES (70, 'neg', -1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO jobs VALUES (70, 'neg', -1);
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE jobs_on_m (id int PRIMARY KEY, val text NOT NULL, n int);
CREATE SCHEMA IF NOT EXISTS other;
ALTER TABLE jobs_on_m RENAME TO tasks_on_m;
CREATE INDEX tasks_on_m_n ON tasks_on_m (n);
ALTER TABLE tasks_on_m ADD CONSTRAINT n_not_negative CHECK (n >= 0);
ALTER TABLE tasks_on_m SET SCHEMA other;
ALTER TABLE other.tasks_on_m RENAME TO jobs_on_m;
ALTER TABLE other.jobs_on_m SET SCHEMA public;
DROP INDEX tasks_on_m_n;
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
INSERT INTO jobs_on_m VALUES (80, 'm', 1) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO jobs VALUES (80, 'm', 1) RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM jobs_on_m WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM jobs WHERE id = 1 RETURNING id;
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
SELECT to_jsonb(r) FROM jobs_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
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
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_k b FULL JOIN jobs_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM jobs_on_m b FULL JOIN jobs_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'jobs'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE jobs_on_main, jobs, jobs_on_f, jobs_on_base_of_f, jobs_on_g, jobs_on_base_of_g, jobs_on_k, jobs_on_base_of_k, jobs_on_m, jobs_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP SCHEMA other;
