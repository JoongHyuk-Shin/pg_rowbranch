\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int NOT NULL, note text);
INSERT INTO shop (a, note) SELECT k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int NOT NULL, note text);
INSERT INTO twin (a, note) SELECT k, 'n' || k FROM generate_series(1, 6) k;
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
INSERT INTO twin (a, note) VALUES (3, 'x') ON CONFLICT (id) DO UPDATE SET a = 30 RETURNING id, a, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (3, 'x') ON CONFLICT (id) DO UPDATE SET a = 30 RETURNING id, a, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 4, note = 'same' RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (4, 'x') ON CONFLICT (id) DO UPDATE SET a = 4, note = 'same' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (40, 'new') ON CONFLICT (id) DO UPDATE SET a = 41 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (40, 'new') ON CONFLICT (id) DO UPDATE SET a = 41 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (40, 'again') ON CONFLICT (id) DO UPDATE SET a = 41, note = excluded.note RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (40, 'again') ON CONFLICT (id) DO UPDATE SET a = 41, note = excluded.note RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (2, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (a, note) VALUES (2, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, a, note FROM twin WHERE id IN (6, 8, 60, 80, 82) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, a, note FROM shop WHERE id IN (6, 8, 60, 80, 82) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (1, 'x') ON CONFLICT (id) DO UPDATE SET a = 100 RETURNING id, a, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (a, note) VALUES (1, 'x') ON CONFLICT (id) DO UPDATE SET a = 100 RETURNING id, a, note;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
INSERT INTO shop (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET a = 5;
\c
SET client_min_messages = warning;
INSERT INTO twin (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET note = 'm' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop (a, note) VALUES (6, 'x') ON CONFLICT (id) DO UPDATE SET note = 'm' RETURNING id, note;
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
