\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE simple (id int PRIMARY KEY, val text NOT NULL, code text);
INSERT INTO simple VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
CREATE TABLE simple_on_main (id int PRIMARY KEY, val text NOT NULL, code text);
INSERT INTO simple_on_main VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
CREATE TABLE simple_on_f (id int PRIMARY KEY, val text NOT NULL, code text);
INSERT INTO simple_on_f VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
CREATE TABLE coded (id int PRIMARY KEY, val text NOT NULL, code text CONSTRAINT coded_code_key UNIQUE);
INSERT INTO coded VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
CREATE TABLE coded_on_main (id int PRIMARY KEY, val text NOT NULL, code text CONSTRAINT coded_on_main_code_key UNIQUE);
INSERT INTO coded_on_main VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
CREATE TABLE coded_on_f (id int PRIMARY KEY, val text NOT NULL, code text CONSTRAINT coded_on_f_code_key UNIQUE);
INSERT INTO coded_on_f VALUES (1, 'a', 'c1'), (2, 'b', 'c2'), (3, 'c', 'c3'), (4, 'd', 'c4');
SELECT rowbranch.enable('simple');
SELECT rowbranch.enable('coded');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO simple SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_on_main_pkey DO UPDATE SET val = simple_on_main.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = simple.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_on_main_pkey DO UPDATE SET val = simple_on_main.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = simple.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT simple_on_main_pkey DO UPDATE SET val = EXCLUDED.val || '+' || simple_on_main.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = EXCLUDED.val || '+' || simple.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_main VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT simple_on_main_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO simple VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT simple_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple_on_main VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple_on_main VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO simple_on_main SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO simple SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, code FROM simple_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, code FROM simple ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_on_f_pkey DO UPDATE SET val = simple_on_f.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = simple.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_on_f_pkey DO UPDATE SET val = simple_on_f.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = simple.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT simple_on_f_pkey DO UPDATE SET val = EXCLUDED.val || '+' || simple_on_f.val RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT simple_pkey DO UPDATE SET val = EXCLUDED.val || '+' || simple.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT simple_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO simple_on_f VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT simple_on_f_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO simple VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT simple_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple_on_f VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO simple VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO simple_on_f VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO simple VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO simple_on_f SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO simple SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, code FROM simple_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, code FROM simple ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO coded SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_on_main_pkey DO UPDATE SET val = coded_on_main.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = coded.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_on_main_pkey DO UPDATE SET val = coded_on_main.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = coded.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT coded_on_main_pkey DO UPDATE SET val = EXCLUDED.val || '+' || coded_on_main.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = EXCLUDED.val || '+' || coded.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_on_main_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT coded_on_main_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT coded_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded_on_main VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded_on_main VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO coded_on_main SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO coded SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (40, 'i', 'c1') ON CONFLICT ON CONSTRAINT coded_on_main_code_key DO UPDATE SET val = coded_on_main.val || '+code' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (40, 'i', 'c1') ON CONFLICT ON CONSTRAINT coded_code_key DO UPDATE SET val = coded.val || '+code' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (41, 'i', 'c41') ON CONFLICT ON CONSTRAINT coded_on_main_code_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (41, 'i', 'c41') ON CONFLICT ON CONSTRAINT coded_code_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (42, 'i', 'c42'), (43, 'j', 'c42') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (42, 'i', 'c42'), (43, 'j', 'c42') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_main VALUES (44, 'i', 'c44'), (45, 'j', 'c44') ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded VALUES (44, 'i', 'c44'), (45, 'j', 'c44') ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded_on_main ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (14, 'i', 'c14'), (14, 'j', 'd14') ON CONFLICT DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (15, 'i', 'c15'), (15, 'j', 'd15') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded SELECT 20 + g % 3, 'bulk' || g, 'b' || g FROM generate_series(1, 9) g ON CONFLICT (id) DO NOTHING RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (1, 'again', 'c1x'), (30, 'new', 'c30'), (30, 'twice', 'd30') ON CONFLICT (id) DO NOTHING RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_on_f_pkey DO UPDATE SET val = coded_on_f.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = coded.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_on_f_pkey DO UPDATE SET val = coded_on_f.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (16, 'i', 'c16') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = coded.val || '+c' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT coded_on_f_pkey DO UPDATE SET val = EXCLUDED.val || '+' || coded_on_f.val RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (2, 'x', 'c2x') ON CONFLICT ON CONSTRAINT coded_pkey DO UPDATE SET val = EXCLUDED.val || '+' || coded.val RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_on_f_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (17, 'i', 'c17') ON CONFLICT ON CONSTRAINT coded_pkey DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT coded_on_f_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (18, 'i', 'c18') ON CONFLICT ON CONSTRAINT coded_nosuch DO NOTHING;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded_on_f VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO coded VALUES (16, 'w', 'w16') ON CONFLICT (id) DO UPDATE SET val = 'with' RETURNING id, val) SELECT * FROM up;
\c
SET client_min_messages = warning;
WITH up AS (INSERT INTO coded_on_f VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH up AS (INSERT INTO coded VALUES (19, 'w', 'w19') ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM up;
\c
SET client_min_messages = warning;
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO coded_on_f SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH src (id, val, code) AS (VALUES (3, 's3', 'e3'), (31, 's31', 'e31')) INSERT INTO coded SELECT * FROM src ON CONFLICT (id) DO UPDATE SET val = EXCLUDED.val RETURNING id, val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, code FROM coded ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (40, 'i', 'c1') ON CONFLICT ON CONSTRAINT coded_on_f_code_key DO UPDATE SET val = coded_on_f.val || '+code' RETURNING id, val;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (40, 'i', 'c1') ON CONFLICT ON CONSTRAINT coded_code_key DO UPDATE SET val = coded.val || '+code' RETURNING id, val;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (41, 'i', 'c41') ON CONFLICT ON CONSTRAINT coded_on_f_code_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (41, 'i', 'c41') ON CONFLICT ON CONSTRAINT coded_code_key DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (42, 'i', 'c42'), (43, 'j', 'c42') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (42, 'i', 'c42'), (43, 'j', 'c42') ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO coded_on_f VALUES (44, 'i', 'c44'), (45, 'j', 'c44') ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO coded VALUES (44, 'i', 'c44'), (45, 'j', 'c44') ON CONFLICT (code) DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SELECT id, val, code FROM coded_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, val, code FROM coded ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE simple_on_main, simple_on_f, coded_on_main, coded_on_f, simple, coded;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
