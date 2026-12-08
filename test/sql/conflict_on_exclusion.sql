\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, during int4range NOT NULL, tag text, CONSTRAINT shop_apart EXCLUDE USING gist (during WITH &&), CONSTRAINT shop_tag_once EXCLUDE (tag WITH =) WHERE (tag <> 'free'));
INSERT INTO shop VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'free');
CREATE TABLE twin (id int PRIMARY KEY, during int4range NOT NULL, tag text, CONSTRAINT twin_apart EXCLUDE USING gist (during WITH &&), CONSTRAINT twin_tag_once EXCLUDE (tag WITH =) WHERE (tag <> 'free'));
INSERT INTO twin VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'free');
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
INSERT INTO twin VALUES (4, '[3,4)', 'c') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, '[3,4)', 'c') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (4, '[50,60)', 'c') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (4, '[50,60)', 'c') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT twin_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT shop_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (5, '[70,80)', 'free') ON CONFLICT ON CONSTRAINT twin_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (5, '[70,80)', 'free') ON CONFLICT ON CONSTRAINT shop_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT twin_apart DO UPDATE SET tag = 'y';
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT shop_apart DO UPDATE SET tag = 'y';
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT twin_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT shop_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (7, '[12,13)', 'f') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (7, '[12,13)', 'f') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (7, '[100,110)', 'f'), (8, '[105,120)', 'g') ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (7, '[100,110)', 'f'), (8, '[105,120)', 'g') ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (9, '[130,140)', 'b') ON CONFLICT ON CONSTRAINT twin_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (9, '[130,140)', 'b') ON CONFLICT ON CONSTRAINT shop_tag_once DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin SELECT 20 + k, int4range(k * 3, k * 3 + 2), 't' || k FROM generate_series(60, 63) k ON CONFLICT ON CONSTRAINT twin_apart DO NOTHING RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop SELECT 20 + k, int4range(k * 3, k * 3 + 2), 't' || k FROM generate_series(60, 63) k ON CONFLICT ON CONSTRAINT shop_apart DO NOTHING RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (10, '[200,210)', 'z') ON CONFLICT ON CONSTRAINT twin_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (10, '[200,210)', 'z') ON CONFLICT ON CONSTRAINT shop_pkey DO NOTHING RETURNING id;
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
