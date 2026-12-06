\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, n numeric(6,1) UNIQUE, at timestamp(0) UNIQUE, tag varchar(3) UNIQUE, note text);
INSERT INTO shop SELECT k, k, timestamp '2026-01-01 00:00:00' + k * interval '1 hour', 'tg' || k, 'n' || k FROM generate_series(1, 8) k;
CREATE TYPE shop_pair AS (x int, y text);
CREATE TABLE shop_boxes (id int PRIMARY KEY, p shop_pair, note text);
INSERT INTO shop_boxes VALUES (1, ROW(1, 'a'), 'n1'), (2, ROW(2, 'b'), 'n2'), (5, ROW(5, 'e'), 'n5');
CREATE TABLE twin (id int PRIMARY KEY, n numeric(6,1) UNIQUE, at timestamp(0) UNIQUE, tag varchar(3) UNIQUE, note text);
INSERT INTO twin SELECT k, k, timestamp '2026-01-01 00:00:00' + k * interval '1 hour', 'tg' || k, 'n' || k FROM generate_series(1, 8) k;
CREATE TYPE twin_pair AS (x int, y text);
CREATE TABLE twin_boxes (id int PRIMARY KEY, p twin_pair, note text);
INSERT INTO twin_boxes VALUES (1, ROW(1, 'a'), 'n1'), (2, ROW(2, 'b'), 'n2'), (5, ROW(5, 'e'), 'n5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
SELECT rowbranch.enable('shop_boxes');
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
INSERT INTO twin (id, n, note) VALUES (101, 1.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, n, note) VALUES (101, 1.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, n, note) VALUES (102, 2.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'hit ' || excluded.n RETURNING id, n, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, n, note) VALUES (102, 2.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'hit ' || excluded.n RETURNING id, n, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, at, note) VALUES (103, '2026-01-01 03:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'at hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, at, note) VALUES (103, '2026-01-01 03:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'at hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, tag, note) VALUES (104, 'tg4  ', 'x') ON CONFLICT (tag) DO UPDATE SET note = 'tag hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, tag, note) VALUES (104, 'tg4  ', 'x') ON CONFLICT (tag) DO UPDATE SET note = 'tag hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, n, note) VALUES (105, 9.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, n, note) VALUES (105, 9.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, n, note) VALUES (106, 99999.96, 'x') ON CONFLICT (n) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, n, note) VALUES (106, 99999.96, 'x') ON CONFLICT (n) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, tag, note) VALUES (107, 'long', 'x') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, tag, note) VALUES (107, 'long', 'x') ON CONFLICT (tag) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, note) VALUES (1.4, 'x') ON CONFLICT (id) DO UPDATE SET note = 'int hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, note) VALUES (1.4, 'x') ON CONFLICT (id) DO UPDATE SET note = 'int hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin_boxes VALUES (1, ROW(9, 'z'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;
\c
SET client_min_messages = warning;
INSERT INTO shop_boxes VALUES (1, ROW(9, 'z'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;
\c
SET client_min_messages = warning;
INSERT INTO twin_boxes (id, p.y) VALUES (3, 'c') ON CONFLICT (id) DO NOTHING RETURNING id, p;
\c
SET client_min_messages = warning;
INSERT INTO shop_boxes (id, p.y) VALUES (3, 'c') ON CONFLICT (id) DO NOTHING RETURNING id, p;
\c
SET client_min_messages = warning;
INSERT INTO twin_boxes (id, p.y, note) VALUES (2, 'q', 'x') ON CONFLICT (id) DO UPDATE SET note = 'box hit' RETURNING id, p, note;
\c
SET client_min_messages = warning;
INSERT INTO shop_boxes (id, p.y, note) VALUES (2, 'q', 'x') ON CONFLICT (id) DO UPDATE SET note = 'box hit' RETURNING id, p, note;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin WHERE id IN (1, 2, 3, 4, 101, 102, 103, 104) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, note FROM shop WHERE id IN (1, 2, 3, 4, 101, 102, 103, 104) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, n, note) VALUES (201, 5.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, n, note) VALUES (201, 5.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, n, note) VALUES (202, 6.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'f hit ' || excluded.n RETURNING id, n, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, n, note) VALUES (202, 6.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'f hit ' || excluded.n RETURNING id, n, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, at, note) VALUES (203, '2026-01-01 07:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'f at hit' RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, at, note) VALUES (203, '2026-01-01 07:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'f at hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin_boxes VALUES (5, ROW(8, 'y'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_boxes VALUES (5, ROW(8, 'y'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;
\c
SET client_min_messages = warning;
SELECT id, note FROM twin WHERE id IN (5, 6, 7, 201, 202, 203) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, note FROM shop WHERE id IN (5, 6, 7, 201, 202, 203) ORDER BY id;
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
SELECT to_jsonb(r) FROM twin_boxes r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_boxes r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_boxes, shop, shop_boxes;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP TYPE shop_pair, twin_pair;
