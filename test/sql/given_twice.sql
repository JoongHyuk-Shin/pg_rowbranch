\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO shop SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO twin SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;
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
INSERT INTO twin VALUES (3, 300, 'a'), (3, 301, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (3, 300, 'a'), (3, 301, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (50, 500, 'a'), (50, 501, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (50, 500, 'a'), (50, 501, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (51, 510, 'a'), (51, 511, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (51, 510, 'a'), (51, 511, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (52, 20, 'a'), (53, 20, 'b') ON CONFLICT (code) DO UPDATE SET note = twin.note || excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (52, 20, 'a'), (53, 20, 'b') ON CONFLICT (code) DO UPDATE SET note = shop.note || excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (1, 540, 'a'), (4, 550, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (1, 540, 'a'), (4, 550, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin WHERE id IN (1, 2, 3, 4, 50, 51, 52, 53) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, note FROM shop WHERE id IN (1, 2, 3, 4, 50, 51, 52, 53) ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (8, 800, 'a'), (8, 801, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (8, 800, 'a'), (8, 801, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (60, 600, 'a'), (60, 601, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (60, 600, 'a'), (60, 601, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (61, 610, 'a'), (61, 611, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (61, 610, 'a'), (61, 611, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (62, 70, 'a'), (63, 70, 'b') ON CONFLICT (code) DO UPDATE SET note = twin.note || excluded.note;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (62, 70, 'a'), (63, 70, 'b') ON CONFLICT (code) DO UPDATE SET note = shop.note || excluded.note;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, 640, 'a'), (6, 650, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (5, 640, 'a'), (6, 650, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, code, note FROM twin WHERE id IN (5, 6, 7, 8, 60, 61, 62, 63) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, note FROM shop WHERE id IN (5, 6, 7, 8, 60, 61, 62, 63) ORDER BY id;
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
