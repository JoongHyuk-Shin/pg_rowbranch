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
DELETE FROM jobs_on_f WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM jobs WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (VALUES (1, 'm1'), (20, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (VALUES (1, 'm1'), (20, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (VALUES (2), (3), (20)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (VALUES (2), (3), (20)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (SELECT id, n FROM jobs_on_main WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (SELECT id, n FROM jobs WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
WITH m AS (MERGE INTO jobs_on_main t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
WITH m AS (MERGE INTO jobs t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_main t USING (VALUES (20)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
MERGE INTO jobs t USING (VALUES (20)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
SELECT id, val, n FROM jobs_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, n FROM jobs ORDER BY id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (VALUES (1, 'm1'), (30, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (VALUES (1, 'm1'), (30, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (VALUES (2), (3), (30)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (VALUES (2), (3), (30)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (SELECT id, n FROM jobs_on_f WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (SELECT id, n FROM jobs WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
WITH m AS (MERGE INTO jobs_on_f t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH m AS (MERGE INTO jobs t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_f t USING (VALUES (30)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO jobs t USING (VALUES (30)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
SELECT id, val, n FROM jobs_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, n FROM jobs ORDER BY id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (VALUES (1, 'm1'), (40, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (1, 'm1'), (40, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (VALUES (2), (3), (40)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (2), (3), (40)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (SELECT id, n FROM jobs_on_g WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (SELECT id, n FROM jobs WHERE n > 100) s ON t.id = s.id + 4 WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT VALUES (s.id + 4, 'self', s.n);
\c
SET client_min_messages = warning;
WITH m AS (MERGE INTO jobs_on_g t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
WITH m AS (MERGE INTO jobs t USING (VALUES (5, 'cte')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val RETURNING t.id) SELECT count(*) FROM m;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (6), (6)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (4, 'x')) s(id, val) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, val) VALUES (s.id, s.val) WHEN MATCHED THEN DELETE RETURNING merge_action(), old.id;
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_g t USING (VALUES (40)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (40)) s(id) ON false WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'dup', 1);
\c
SET client_min_messages = warning;
SELECT id, val, n FROM jobs_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, val, n FROM jobs ORDER BY id;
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
MERGE INTO jobs_on_g t USING (VALUES (5)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DELETE WHEN MATCHED THEN UPDATE SET val = 'only';
SELECT id, val, n FROM jobs_on_g ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
MERGE INTO jobs t USING (VALUES (5)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DELETE WHEN MATCHED THEN UPDATE SET val = 'only';
SELECT id, val, n FROM jobs ORDER BY id;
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
MERGE INTO jobs_on_m t USING (VALUES (1, 'm1'), (50, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
MERGE INTO jobs t USING (VALUES (1, 'm1'), (50, 'm-new')) s(id, val) ON t.id = s.id WHEN MATCHED THEN UPDATE SET val = s.val WHEN NOT MATCHED THEN INSERT (id, val, n) VALUES (s.id, s.val, 0) RETURNING merge_action(), t.id, t.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
MERGE INTO jobs_on_m t USING (VALUES (2), (3), (50)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
MERGE INTO jobs t USING (VALUES (2), (3), (50)) s(id) ON t.id = s.id WHEN MATCHED AND t.n >= 3 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 100 WHEN NOT MATCHED BY SOURCE AND t.id >= 7 THEN UPDATE SET val = 'unsourced' RETURNING merge_action(), old.val, new.val, t.id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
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
