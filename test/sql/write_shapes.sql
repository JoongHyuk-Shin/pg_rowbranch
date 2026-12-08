\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TYPE pair AS (a text, b int);
CREATE TABLE shapes (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);
INSERT INTO shapes VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), (5, ROW('v', 5), 5, 'five');
CREATE TABLE shapes_m (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);
INSERT INTO shapes_m VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), (5, ROW('v', 5), 5, 'five');
CREATE TABLE plain_f (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);
INSERT INTO plain_f VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), (5, ROW('v', 5), 5, 'five');
CREATE TABLE plain_m (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);
INSERT INTO plain_m VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), (5, ROW('v', 5), 5, 'five');
CREATE TABLE plain_start (id int PRIMARY KEY, c pair, n int DEFAULT 7, t text);
INSERT INTO plain_start VALUES (1, ROW('x', 1), 1, 'one'), (2, ROW('y', 2), 2, 'two'), (3, NULL, 3, 'three'), (4, ROW('z', 4), 4, 'four'), (5, ROW('v', 5), 5, 'five');
SELECT rowbranch.enable('shapes');
SELECT rowbranch.enable('shapes_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SELECT s FROM plain_f s WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT s FROM shapes s WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM plain_f s WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(s) FROM shapes s WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE plain_f SET c = ROW('a', 1) WHERE id = 1 RETURNING c;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes SET c = ROW('a', 1) WHERE id = 1 RETURNING c;
\c
SET client_min_messages = warning;
UPDATE plain_f SET c = ('b', 2) WHERE id = 1 RETURNING (c).a, (c).b;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes SET c = ('b', 2) WHERE id = 1 RETURNING (c).a, (c).b;
\c
SET client_min_messages = warning;
UPDATE plain_f SET (c, t) = (ROW('q', 9), 'tt') WHERE id = 1 RETURNING c, t;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes SET (c, t) = (ROW('q', 9), 'tt') WHERE id = 1 RETURNING c, t;
\c
SET client_min_messages = warning;
UPDATE plain_f SET c = ROW('p', n) WHERE id IN (2, 3) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes SET c = ROW('p', n) WHERE id IN (2, 3) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO plain_f (id, c) VALUES (12, ROW('i', 1)) RETURNING c;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shapes (id, c) VALUES (12, ROW('i', 1)) RETURNING c;
\c
SET client_min_messages = warning;
INSERT INTO plain_f (id, c) VALUES (13, ('j', 2)), (14, NULL) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shapes (id, c) VALUES (13, ('j', 2)), (14, NULL) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE plain_f SET t = 'x' WHERE id = 2 RETURNING plain_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes SET t = 'x' WHERE id = 2 RETURNING shapes;
\c
SET client_min_messages = warning;
UPDATE plain_f s SET t = 'y' WHERE id = 2 RETURNING s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET t = 'y' WHERE id = 2 RETURNING s;
\c
SET client_min_messages = warning;
UPDATE plain_f s SET t = 'z' WHERE id = 2 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET t = 'z' WHERE id = 2 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
UPDATE plain_f s SET t = 'w' WHERE id IN (2, 4) RETURNING row_to_json(s)::jsonb \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET t = 'w' WHERE id IN (2, 4) RETURNING row_to_json(s)::jsonb \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE plain_f s SET t = (s).t || '!' WHERE id = 3 RETURNING t;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET t = (s).t || '!' WHERE id = 3 RETURNING t;
\c
SET client_min_messages = warning;
UPDATE plain_f s SET n = n + 1 WHERE s IS NOT NULL AND id = 5 RETURNING n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET n = n + 1 WHERE s IS NOT NULL AND id = 5 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE plain_f s SET n = n + 1 WHERE id = 5 RETURNING to_jsonb(old), to_jsonb(new);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET n = n + 1 WHERE id = 5 RETURNING to_jsonb(old), to_jsonb(new);
\c
SET client_min_messages = warning;
UPDATE plain_f s SET n = n + 1 WHERE id = 5 RETURNING old.n, new.n, s.n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shapes s SET n = n + 1 WHERE id = 5 RETURNING old.n, new.n, s.n;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE plain_f s SET n = n + 1 WHERE id = 5 RETURNING s) SELECT to_jsonb(u.s) FROM u;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH u AS (UPDATE shapes s SET n = n + 1 WHERE id = 5 RETURNING s) SELECT to_jsonb(u.s) FROM u;
\c
SET client_min_messages = warning;
INSERT INTO plain_f (id, t) VALUES (10, 'ten') RETURNING plain_f;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shapes (id, t) VALUES (10, 'ten') RETURNING shapes;
\c
SET client_min_messages = warning;
INSERT INTO plain_f AS s (id, t) VALUES (11, 'eleven') RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shapes AS s (id, t) VALUES (11, 'eleven') RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
INSERT INTO plain_f AS s (id, t) VALUES (11, 'again') ON CONFLICT (id) DO UPDATE SET t = EXCLUDED.t RETURNING s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shapes AS s (id, t) VALUES (11, 'again') ON CONFLICT (id) DO UPDATE SET t = EXCLUDED.t RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM plain_f s WHERE id = 4 RETURNING s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shapes s WHERE id = 4 RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM plain_f s WHERE id = 3 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shapes s WHERE id = 3 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM plain_f s ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(s) FROM shapes s ORDER BY id;
\c
SET client_min_messages = warning;
SELECT s FROM plain_m s WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT s FROM shapes_m s WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM plain_m s WHERE id = 2;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM shapes_m s WHERE id = 2;
\c
SET client_min_messages = warning;
UPDATE plain_m SET c = ROW('a', 1) WHERE id = 1 RETURNING c;
\c
SET client_min_messages = warning;
UPDATE shapes_m SET c = ROW('a', 1) WHERE id = 1 RETURNING c;
\c
SET client_min_messages = warning;
UPDATE plain_m SET c = ('b', 2) WHERE id = 1 RETURNING (c).a, (c).b;
\c
SET client_min_messages = warning;
UPDATE shapes_m SET c = ('b', 2) WHERE id = 1 RETURNING (c).a, (c).b;
\c
SET client_min_messages = warning;
UPDATE plain_m SET (c, t) = (ROW('q', 9), 'tt') WHERE id = 1 RETURNING c, t;
\c
SET client_min_messages = warning;
UPDATE shapes_m SET (c, t) = (ROW('q', 9), 'tt') WHERE id = 1 RETURNING c, t;
\c
SET client_min_messages = warning;
UPDATE plain_m SET c = ROW('p', n) WHERE id IN (2, 3) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shapes_m SET c = ROW('p', n) WHERE id IN (2, 3) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO plain_m (id, c) VALUES (12, ROW('i', 1)) RETURNING c;
\c
SET client_min_messages = warning;
INSERT INTO shapes_m (id, c) VALUES (12, ROW('i', 1)) RETURNING c;
\c
SET client_min_messages = warning;
INSERT INTO plain_m (id, c) VALUES (13, ('j', 2)), (14, NULL) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO shapes_m (id, c) VALUES (13, ('j', 2)), (14, NULL) RETURNING id, c \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE plain_m SET t = 'x' WHERE id = 2 RETURNING plain_m;
\c
SET client_min_messages = warning;
UPDATE shapes_m SET t = 'x' WHERE id = 2 RETURNING shapes_m;
\c
SET client_min_messages = warning;
UPDATE plain_m s SET t = 'y' WHERE id = 2 RETURNING s;
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET t = 'y' WHERE id = 2 RETURNING s;
\c
SET client_min_messages = warning;
UPDATE plain_m s SET t = 'z' WHERE id = 2 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET t = 'z' WHERE id = 2 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
UPDATE plain_m s SET t = 'w' WHERE id IN (2, 4) RETURNING row_to_json(s)::jsonb \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET t = 'w' WHERE id IN (2, 4) RETURNING row_to_json(s)::jsonb \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE plain_m s SET t = (s).t || '!' WHERE id = 3 RETURNING t;
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET t = (s).t || '!' WHERE id = 3 RETURNING t;
\c
SET client_min_messages = warning;
UPDATE plain_m s SET n = n + 1 WHERE s IS NOT NULL AND id = 5 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET n = n + 1 WHERE s IS NOT NULL AND id = 5 RETURNING n;
\c
SET client_min_messages = warning;
UPDATE plain_m s SET n = n + 1 WHERE id = 5 RETURNING to_jsonb(old), to_jsonb(new);
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET n = n + 1 WHERE id = 5 RETURNING to_jsonb(old), to_jsonb(new);
\c
SET client_min_messages = warning;
UPDATE plain_m s SET n = n + 1 WHERE id = 5 RETURNING old.n, new.n, s.n;
\c
SET client_min_messages = warning;
UPDATE shapes_m s SET n = n + 1 WHERE id = 5 RETURNING old.n, new.n, s.n;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE plain_m s SET n = n + 1 WHERE id = 5 RETURNING s) SELECT to_jsonb(u.s) FROM u;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE shapes_m s SET n = n + 1 WHERE id = 5 RETURNING s) SELECT to_jsonb(u.s) FROM u;
\c
SET client_min_messages = warning;
INSERT INTO plain_m (id, t) VALUES (10, 'ten') RETURNING plain_m;
\c
SET client_min_messages = warning;
INSERT INTO shapes_m (id, t) VALUES (10, 'ten') RETURNING shapes_m;
\c
SET client_min_messages = warning;
INSERT INTO plain_m AS s (id, t) VALUES (11, 'eleven') RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
INSERT INTO shapes_m AS s (id, t) VALUES (11, 'eleven') RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
INSERT INTO plain_m AS s (id, t) VALUES (11, 'again') ON CONFLICT (id) DO UPDATE SET t = EXCLUDED.t RETURNING s;
\c
SET client_min_messages = warning;
INSERT INTO shapes_m AS s (id, t) VALUES (11, 'again') ON CONFLICT (id) DO UPDATE SET t = EXCLUDED.t RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM plain_m s WHERE id = 4 RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM shapes_m s WHERE id = 4 RETURNING s;
\c
SET client_min_messages = warning;
DELETE FROM plain_m s WHERE id = 3 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
DELETE FROM shapes_m s WHERE id = 3 RETURNING to_jsonb(s);
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM plain_m s ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM shapes_m s ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM shapes s ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(s) FROM plain_start s ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE plain_f, plain_m, plain_start, shapes, shapes_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE pair;
