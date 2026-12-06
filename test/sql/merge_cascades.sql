\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, up int REFERENCES shop ON DELETE CASCADE, n int);
INSERT INTO shop VALUES (1, NULL, 0), (3, NULL, 0), (4, 1, 0), (5, NULL, 0), (6, NULL, 0), (7, 5, 0), (8, NULL, 0);
CREATE TABLE shop_marks (id int PRIMARY KEY, node int REFERENCES shop);
INSERT INTO shop_marks VALUES (2, 4), (3, 7);
CREATE TABLE twin (id int PRIMARY KEY, up int REFERENCES twin ON DELETE CASCADE, n int);
INSERT INTO twin VALUES (1, NULL, 0), (3, NULL, 0), (4, 1, 0), (5, NULL, 0), (6, NULL, 0), (7, 5, 0), (8, NULL, 0);
CREATE TABLE twin_marks (id int PRIMARY KEY, node int REFERENCES twin);
INSERT INTO twin_marks VALUES (2, 4), (3, 7);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_marks');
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
MERGE INTO twin t USING (VALUES (1), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET client_min_messages = warning;
MERGE INTO shop t USING (VALUES (1), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_marks m WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = m.node));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_marks m WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = m.node));
\c
SET client_min_messages = warning;
MERGE INTO twin t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1);
\c
SET client_min_messages = warning;
MERGE INTO shop t USING (VALUES (1), (9)) v(k) ON t.id = v.k WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.k, NULL, 1);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM twin), (SELECT count(*) FROM twin_marks m WHERE NOT EXISTS (SELECT 1 FROM twin p WHERE p.id = m.node));
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM shop), (SELECT count(*) FROM shop_marks m WHERE NOT EXISTS (SELECT 1 FROM shop p WHERE p.id = m.node));
\c
SET client_min_messages = warning;
MERGE INTO twin t USING (VALUES (8), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 8 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 7;
\c
SET client_min_messages = warning;
MERGE INTO shop t USING (VALUES (8), (3)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 8 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 7;
\c
SET client_min_messages = warning;
SELECT id, up, n FROM twin WHERE id IN (1, 3, 4, 8, 9) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, up, n FROM shop WHERE id IN (1, 3, 4, 8, 9) ORDER BY id;
\c
SET client_min_messages = warning;
MERGE INTO twin t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 5;
\c
SET client_min_messages = warning;
SELECT id, up, n FROM twin WHERE id IN (5, 6, 7) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, up, n FROM shop WHERE id IN (5, 6, 7) ORDER BY id;
\c
SET client_min_messages = warning;
MERGE INTO twin t USING (VALUES (6)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = 6;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (6)) v(k) ON t.id = v.k WHEN MATCHED THEN UPDATE SET n = 6;
\c
SET client_min_messages = warning;
DELETE FROM twin_marks WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_marks WHERE id = 3 RETURNING id;
\c
SET client_min_messages = warning;
MERGE INTO twin t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 9;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (5), (6)) v(k) ON t.id = v.k WHEN MATCHED AND v.k = 5 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 9;
\c
SET client_min_messages = warning;
SELECT id, up, n FROM twin WHERE id IN (5, 6, 7) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, up, n FROM shop WHERE id IN (5, 6, 7) ORDER BY id;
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
SELECT to_jsonb(r) FROM twin_marks r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_marks r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_marks, shop, shop_marks;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
