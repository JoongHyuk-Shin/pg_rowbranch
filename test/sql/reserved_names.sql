\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rb_branch (id int PRIMARY KEY, rb_branch int, val text);
INSERT INTO shop_rb_branch SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_branch (id int PRIMARY KEY, rb_branch int, val text);
INSERT INTO twin_rb_branch SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_seq (id int PRIMARY KEY, rb_seq int, val text);
INSERT INTO shop_rb_seq SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_seq (id int PRIMARY KEY, rb_seq int, val text);
INSERT INTO twin_rb_seq SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_dead (id int PRIMARY KEY, rb_dead int, val text);
INSERT INTO shop_rb_dead SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_dead (id int PRIMARY KEY, rb_dead int, val text);
INSERT INTO twin_rb_dead SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_until (id int PRIMARY KEY, rb_until int, val text);
INSERT INTO shop_rb_until SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_until (id int PRIMARY KEY, rb_until int, val text);
INSERT INTO twin_rb_until SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_new (id int PRIMARY KEY, rb_new int, val text);
INSERT INTO shop_rb_new SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_new (id int PRIMARY KEY, rb_new int, val text);
INSERT INTO twin_rb_new SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_old (id int PRIMARY KEY, rb_old int, val text);
INSERT INTO shop_rb_old SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_old (id int PRIMARY KEY, rb_old int, val text);
INSERT INTO twin_rb_old SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE shop_rb_key (id int PRIMARY KEY, rb_key int, val text);
INSERT INTO shop_rb_key SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
CREATE TABLE twin_rb_key (id int PRIMARY KEY, rb_key int, val text);
INSERT INTO twin_rb_key SELECT k, k * 2, 'v' || k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_branch');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_seq');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_dead');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_until');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_new');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_old');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rb_key');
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
SELECT id, rb_branch, val FROM twin_rb_branch ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_branch, val FROM shop_rb_branch ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_branch VALUES (10, 7, 'new') RETURNING rb_branch;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_branch VALUES (10, 7, 'new') RETURNING rb_branch;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_branch (id, rb_branch) VALUES (1001, 8) RETURNING id, rb_branch;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_branch (id, rb_branch) VALUES (1001, 8) RETURNING id, rb_branch;
\c
SET client_min_messages = warning;
UPDATE twin_rb_branch SET rb_branch = rb_branch + 1 WHERE id <= 2 RETURNING id, rb_branch \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_branch SET rb_branch = rb_branch + 1 WHERE id <= 2 RETURNING id, rb_branch \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_branch SET rb_branch = NULL, val = 'f' WHERE id = 1001 RETURNING rb_branch;
\c
SET client_min_messages = warning;
UPDATE shop_rb_branch SET rb_branch = NULL, val = 'f' WHERE id = 1001 RETURNING rb_branch;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_branch WHERE rb_branch = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_branch WHERE rb_branch = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_branch VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_branch = EXCLUDED.rb_branch RETURNING rb_branch;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_branch VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_branch = EXCLUDED.rb_branch RETURNING rb_branch;
\c
SET client_min_messages = warning;
SELECT id, rb_branch, val FROM twin_rb_branch WHERE rb_branch IS NOT NULL AND id < 1000 ORDER BY rb_branch;
\c
SET client_min_messages = warning;
SELECT id, rb_branch, val FROM shop_rb_branch WHERE rb_branch IS NOT NULL AND id < 1000 ORDER BY rb_branch;
\c
SET client_min_messages = warning;
SELECT id, rb_seq, val FROM twin_rb_seq ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_seq, val FROM shop_rb_seq ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_seq VALUES (10, 7, 'new') RETURNING rb_seq;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_seq VALUES (10, 7, 'new') RETURNING rb_seq;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_seq (id, rb_seq) VALUES (1001, 8) RETURNING id, rb_seq;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_seq (id, rb_seq) VALUES (1001, 8) RETURNING id, rb_seq;
\c
SET client_min_messages = warning;
UPDATE twin_rb_seq SET rb_seq = rb_seq + 1 WHERE id <= 2 RETURNING id, rb_seq \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_seq SET rb_seq = rb_seq + 1 WHERE id <= 2 RETURNING id, rb_seq \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_seq SET rb_seq = NULL, val = 'f' WHERE id = 1001 RETURNING rb_seq;
\c
SET client_min_messages = warning;
UPDATE shop_rb_seq SET rb_seq = NULL, val = 'f' WHERE id = 1001 RETURNING rb_seq;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_seq WHERE rb_seq = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_seq WHERE rb_seq = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_seq VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_seq = EXCLUDED.rb_seq RETURNING rb_seq;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_seq VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_seq = EXCLUDED.rb_seq RETURNING rb_seq;
\c
SET client_min_messages = warning;
SELECT id, rb_seq, val FROM twin_rb_seq WHERE rb_seq IS NOT NULL AND id < 1000 ORDER BY rb_seq;
\c
SET client_min_messages = warning;
SELECT id, rb_seq, val FROM shop_rb_seq WHERE rb_seq IS NOT NULL AND id < 1000 ORDER BY rb_seq;
\c
SET client_min_messages = warning;
SELECT id, rb_dead, val FROM twin_rb_dead ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_dead, val FROM shop_rb_dead ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_dead VALUES (10, 7, 'new') RETURNING rb_dead;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_dead VALUES (10, 7, 'new') RETURNING rb_dead;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_dead (id, rb_dead) VALUES (1001, 8) RETURNING id, rb_dead;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_dead (id, rb_dead) VALUES (1001, 8) RETURNING id, rb_dead;
\c
SET client_min_messages = warning;
UPDATE twin_rb_dead SET rb_dead = rb_dead + 1 WHERE id <= 2 RETURNING id, rb_dead \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_dead SET rb_dead = rb_dead + 1 WHERE id <= 2 RETURNING id, rb_dead \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_dead SET rb_dead = NULL, val = 'f' WHERE id = 1001 RETURNING rb_dead;
\c
SET client_min_messages = warning;
UPDATE shop_rb_dead SET rb_dead = NULL, val = 'f' WHERE id = 1001 RETURNING rb_dead;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_dead WHERE rb_dead = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_dead WHERE rb_dead = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_dead VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_dead = EXCLUDED.rb_dead RETURNING rb_dead;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_dead VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_dead = EXCLUDED.rb_dead RETURNING rb_dead;
\c
SET client_min_messages = warning;
SELECT id, rb_dead, val FROM twin_rb_dead WHERE rb_dead IS NOT NULL AND id < 1000 ORDER BY rb_dead;
\c
SET client_min_messages = warning;
SELECT id, rb_dead, val FROM shop_rb_dead WHERE rb_dead IS NOT NULL AND id < 1000 ORDER BY rb_dead;
\c
SET client_min_messages = warning;
SELECT id, rb_until, val FROM twin_rb_until ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_until, val FROM shop_rb_until ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_until VALUES (10, 7, 'new') RETURNING rb_until;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_until VALUES (10, 7, 'new') RETURNING rb_until;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_until (id, rb_until) VALUES (1001, 8) RETURNING id, rb_until;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_until (id, rb_until) VALUES (1001, 8) RETURNING id, rb_until;
\c
SET client_min_messages = warning;
UPDATE twin_rb_until SET rb_until = rb_until + 1 WHERE id <= 2 RETURNING id, rb_until \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_until SET rb_until = rb_until + 1 WHERE id <= 2 RETURNING id, rb_until \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_until SET rb_until = NULL, val = 'f' WHERE id = 1001 RETURNING rb_until;
\c
SET client_min_messages = warning;
UPDATE shop_rb_until SET rb_until = NULL, val = 'f' WHERE id = 1001 RETURNING rb_until;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_until WHERE rb_until = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_until WHERE rb_until = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_until VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_until = EXCLUDED.rb_until RETURNING rb_until;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_until VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_until = EXCLUDED.rb_until RETURNING rb_until;
\c
SET client_min_messages = warning;
SELECT id, rb_until, val FROM twin_rb_until WHERE rb_until IS NOT NULL AND id < 1000 ORDER BY rb_until;
\c
SET client_min_messages = warning;
SELECT id, rb_until, val FROM shop_rb_until WHERE rb_until IS NOT NULL AND id < 1000 ORDER BY rb_until;
\c
SET client_min_messages = warning;
SELECT id, rb_new, val FROM twin_rb_new ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_new, val FROM shop_rb_new ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_new VALUES (10, 7, 'new') RETURNING rb_new;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_new VALUES (10, 7, 'new') RETURNING rb_new;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_new (id, rb_new) VALUES (1001, 8) RETURNING id, rb_new;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_new (id, rb_new) VALUES (1001, 8) RETURNING id, rb_new;
\c
SET client_min_messages = warning;
UPDATE twin_rb_new SET rb_new = rb_new + 1 WHERE id <= 2 RETURNING id, rb_new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_new SET rb_new = rb_new + 1 WHERE id <= 2 RETURNING id, rb_new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_new SET rb_new = NULL, val = 'f' WHERE id = 1001 RETURNING rb_new;
\c
SET client_min_messages = warning;
UPDATE shop_rb_new SET rb_new = NULL, val = 'f' WHERE id = 1001 RETURNING rb_new;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_new WHERE rb_new = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_new WHERE rb_new = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_new VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_new = EXCLUDED.rb_new RETURNING rb_new;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_new VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_new = EXCLUDED.rb_new RETURNING rb_new;
\c
SET client_min_messages = warning;
SELECT id, rb_new, val FROM twin_rb_new WHERE rb_new IS NOT NULL AND id < 1000 ORDER BY rb_new;
\c
SET client_min_messages = warning;
SELECT id, rb_new, val FROM shop_rb_new WHERE rb_new IS NOT NULL AND id < 1000 ORDER BY rb_new;
\c
SET client_min_messages = warning;
SELECT id, rb_old, val FROM twin_rb_old ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_old, val FROM shop_rb_old ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_old VALUES (10, 7, 'new') RETURNING rb_old;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_old VALUES (10, 7, 'new') RETURNING rb_old;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_old (id, rb_old) VALUES (1001, 8) RETURNING id, rb_old;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_old (id, rb_old) VALUES (1001, 8) RETURNING id, rb_old;
\c
SET client_min_messages = warning;
UPDATE twin_rb_old SET rb_old = rb_old + 1 WHERE id <= 2 RETURNING id, rb_old \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_old SET rb_old = rb_old + 1 WHERE id <= 2 RETURNING id, rb_old \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_old SET rb_old = NULL, val = 'f' WHERE id = 1001 RETURNING rb_old;
\c
SET client_min_messages = warning;
UPDATE shop_rb_old SET rb_old = NULL, val = 'f' WHERE id = 1001 RETURNING rb_old;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_old WHERE rb_old = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_old WHERE rb_old = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_old VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_old = EXCLUDED.rb_old RETURNING rb_old;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_old VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_old = EXCLUDED.rb_old RETURNING rb_old;
\c
SET client_min_messages = warning;
SELECT id, rb_old, val FROM twin_rb_old WHERE rb_old IS NOT NULL AND id < 1000 ORDER BY rb_old;
\c
SET client_min_messages = warning;
SELECT id, rb_old, val FROM shop_rb_old WHERE rb_old IS NOT NULL AND id < 1000 ORDER BY rb_old;
\c
SET client_min_messages = warning;
SELECT id, rb_key, val FROM twin_rb_key ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, rb_key, val FROM shop_rb_key ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_key VALUES (10, 7, 'new') RETURNING rb_key;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_key VALUES (10, 7, 'new') RETURNING rb_key;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_key (id, rb_key) VALUES (1001, 8) RETURNING id, rb_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop_rb_key (id, rb_key) VALUES (1001, 8) RETURNING id, rb_key;
\c
SET client_min_messages = warning;
UPDATE twin_rb_key SET rb_key = rb_key + 1 WHERE id <= 2 RETURNING id, rb_key \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE shop_rb_key SET rb_key = rb_key + 1 WHERE id <= 2 RETURNING id, rb_key \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE twin_rb_key SET rb_key = NULL, val = 'f' WHERE id = 1001 RETURNING rb_key;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_rb_key SET rb_key = NULL, val = 'f' WHERE id = 1001 RETURNING rb_key;
\c
SET client_min_messages = warning;
DELETE FROM twin_rb_key WHERE rb_key = 12 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM shop_rb_key WHERE rb_key = 12 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO twin_rb_key VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_key = EXCLUDED.rb_key RETURNING rb_key;
\c
SET client_min_messages = warning;
INSERT INTO shop_rb_key VALUES (1, 0, 'again') ON CONFLICT (id) DO UPDATE SET rb_key = EXCLUDED.rb_key RETURNING rb_key;
\c
SET client_min_messages = warning;
SELECT id, rb_key, val FROM twin_rb_key WHERE rb_key IS NOT NULL AND id < 1000 ORDER BY rb_key;
\c
SET client_min_messages = warning;
SELECT id, rb_key, val FROM shop_rb_key WHERE rb_key IS NOT NULL AND id < 1000 ORDER BY rb_key;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_branch r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_branch r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_seq r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_seq r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_dead r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_dead r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_until r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_until r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_new r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_new r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_old r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_old r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM twin_rb_key r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM shop_rb_key r ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_rb_branch, twin_rb_branch, shop_rb_seq, twin_rb_seq, shop_rb_dead, twin_rb_dead, shop_rb_until, twin_rb_until, shop_rb_new, twin_rb_new, shop_rb_old, twin_rb_old, twin_rb_key, shop_rb_key;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
