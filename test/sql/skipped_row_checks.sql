\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int NOT NULL UNIQUE, qty int CHECK (qty > 0), note text NOT NULL);
INSERT INTO shop SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 6) k;
CREATE TABLE twin (id int PRIMARY KEY, code int NOT NULL UNIQUE, qty int CHECK (qty > 0), note text NOT NULL);
INSERT INTO twin SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 6) k;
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
INSERT INTO twin VALUES (1, 500, -1, 'x') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (1, 500, -1, 'x') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1, 500, 1, NULL) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (1, 500, 1, NULL) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (70, 10, 0, 'x') ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (70, 10, 0, 'x') ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (70, 10, 1, NULL) ON CONFLICT ON CONSTRAINT twin_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (70, 10, 1, NULL) ON CONFLICT ON CONSTRAINT shop_code_key DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (2, 20, 5, 'ok') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (2, 20, 5, 'ok') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (2, 20, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (2, 20, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (2, 20, 5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (2, 20, 5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u' RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, 600, -1, 'x') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (3, 600, -1, 'x') ON CONFLICT DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (3, 600, 1, NULL) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (3, 600, 1, NULL) ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (80, 30, 1, NULL) ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (80, 30, 1, NULL) ON CONFLICT (code) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (80, 800, 8, 'f'), (4, 900, 0, 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (80, 800, 8, 'f'), (4, 900, 0, 'x') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (81, 810, 8, 'f'), (4, 900, 1, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (81, 810, 8, 'f'), (4, 900, 1, 'x') ON CONFLICT (id) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, 40, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (4, 40, -5, 'x') ON CONFLICT (id) DO UPDATE SET note = 'u';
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
