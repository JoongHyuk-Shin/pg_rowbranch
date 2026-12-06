\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO shop (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin (id int PRIMARY KEY, a int NOT NULL, note text, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO twin (id, a, note) SELECT k, k, 'n' || k FROM generate_series(1, 6) k;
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
INSERT INTO twin (id, a, note) VALUES (10, 1, 'x') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (10, 1, 'x') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (10, 2, 'x') ON CONFLICT (s) DO UPDATE SET note = 'hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (10, 2, 'x') ON CONFLICT (s) DO UPDATE SET note = 'hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (10, 100, 'new') ON CONFLICT (s) DO NOTHING RETURNING id, s;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (10, 100, 'new') ON CONFLICT (s) DO NOTHING RETURNING id, s;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (11, 100, 'x') ON CONFLICT (s) DO UPDATE SET note = excluded.note || '!' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (11, 100, 'x') ON CONFLICT (s) DO UPDATE SET note = excluded.note || '!' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (1, 77, 'x') ON CONFLICT (s) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (1, 77, 'x') ON CONFLICT (s) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (12, 1, 'x') ON CONFLICT ON CONSTRAINT twin_s_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop (id, a, note) VALUES (12, 1, 'x') ON CONFLICT ON CONSTRAINT shop_s_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (20, 3, 'f') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (20, 3, 'f') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (20, 4, 'f') ON CONFLICT (s) DO UPDATE SET note = 'f hit' RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (20, 4, 'f') ON CONFLICT (s) DO UPDATE SET note = 'f hit' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (20, 200, 'f'), (21, 200, 'g') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (20, 200, 'f'), (21, 200, 'g') ON CONFLICT (s) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (22, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (22, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 205 RETURNING id, s;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, a, note) VALUES (23, 201, 'f') ON CONFLICT (s) DO UPDATE SET a = 205 RETURNING id, s;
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
DROP TABLE twin, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
