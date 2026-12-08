\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code int UNIQUE, amount int, rowbranch_seen int DEFAULT 7, low text);
INSERT INTO shop (id, code, amount, low) VALUES (1, 10, 1, 'l1'), (2, 20, 1, 'New2'), (3, 30, 1, 'l3');
CREATE UNIQUE INDEX shop_low ON shop (lower(low)) WHERE amount > 0;
CREATE TABLE twin (id int PRIMARY KEY, code int UNIQUE, amount int, rowbranch_seen int DEFAULT 7, low text);
INSERT INTO twin (id, code, amount, low) VALUES (1, 10, 1, 'l1'), (2, 20, 1, 'New2'), (3, 30, 1, 'l3');
CREATE UNIQUE INDEX twin_low ON twin (lower(low)) WHERE amount > 0;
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
INSERT INTO twin (id, code, amount, low) VALUES (1320, 13200, 1, 'l12'), (1321, 13201, 1, 'NEW2') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, amount, low) VALUES (1320, 13200, 1, 'l12'), (1321, 13201, 1, 'NEW2') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, amount, low) VALUES (30, 300, 1, 'l30'), (31, 301, 1, 'L1') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'y', rowbranch_seen = twin.rowbranch_seen + 1 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO shop (id, code, amount, low) VALUES (30, 300, 1, 'l30'), (31, 301, 1, 'L1') ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'y', rowbranch_seen = shop.rowbranch_seen + 1 RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, amount, rowbranch_seen, low) VALUES (1322, 30, 1, 9, 'other') ON CONFLICT (code) DO UPDATE SET rowbranch_seen = excluded.rowbranch_seen RETURNING id, rowbranch_seen;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, amount, rowbranch_seen, low) VALUES (1322, 30, 1, 9, 'other') ON CONFLICT (code) DO UPDATE SET rowbranch_seen = excluded.rowbranch_seen RETURNING id, rowbranch_seen;
\c
SET client_min_messages = warning;
INSERT INTO twin (id, code, amount, low) VALUES (1323, 13203, 1, 'L12') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop (id, code, amount, low) VALUES (1323, 13203, 1, 'L12') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, rowbranch_seen, low FROM twin WHERE id IN (2, 3, 1320, 1321, 1322, 1323) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, rowbranch_seen, low FROM shop WHERE id IN (2, 3, 1320, 1321, 1322, 1323) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rowbranch_seen, low FROM twin WHERE id IN (1, 30, 31) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rowbranch_seen, low FROM shop WHERE id IN (1, 30, 31) ORDER BY id;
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
