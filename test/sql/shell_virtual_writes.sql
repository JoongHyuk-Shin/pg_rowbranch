\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_virtual_writes;
CREATE DATABASE rb_virtual_writes;
\c rb_virtual_writes :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shop (id int PRIMARY KEY, qty int, note text);
CREATE TABLE twin (id int PRIMARY KEY, qty int, note text);
CREATE TABLE fork (id int PRIMARY KEY, qty int, note text);
INSERT INTO shop SELECT k, k % 4, 'n' FROM generate_series(1, 60) k;
INSERT INTO twin SELECT * FROM shop;
INSERT INTO fork SELECT * FROM shop;
\o
\c
\o /dev/null
CREATE TABLE par (id int PRIMARY KEY, qty int);
CREATE TABLE kid (id int PRIMARY KEY, pid int REFERENCES par ON DELETE CASCADE ON UPDATE CASCADE, w int, bad int GENERATED ALWAYS AS (1 / w) VIRTUAL);
INSERT INTO par SELECT k, k % 3 FROM generate_series(1, 9) k;
INSERT INTO kid SELECT k, k, k % 2 FROM generate_series(1, 9) k;
\o
\c
\o /dev/null
CREATE TABLE plain_par (id int PRIMARY KEY, qty int);
CREATE TABLE plain_kid (id int PRIMARY KEY, pid int REFERENCES plain_par ON DELETE CASCADE ON UPDATE CASCADE, w int, bad int GENERATED ALWAYS AS (1 / w) VIRTUAL);
INSERT INTO plain_par SELECT k, k % 3 FROM generate_series(1, 9) k;
INSERT INTO plain_kid SELECT k, k, k % 2 FROM generate_series(1, 9) k;
\o
\c
\o /dev/null
CREATE TABLE fork_par (id int PRIMARY KEY, qty int);
CREATE TABLE fork_kid (id int PRIMARY KEY, pid int REFERENCES fork_par ON DELETE CASCADE ON UPDATE CASCADE, w int, bad int GENERATED ALWAYS AS (1 / w) VIRTUAL);
INSERT INTO fork_par SELECT k, k % 3 FROM generate_series(1, 9) k;
INSERT INTO fork_kid SELECT k, k, k % 2 FROM generate_series(1, 9) k;
\o
\c
\o /dev/null
CREATE TABLE chk (id int PRIMARY KEY, qty int, per int GENERATED ALWAYS AS (100 / qty) VIRTUAL CHECK (per < 50));
INSERT INTO chk VALUES (1, 4), (2, 5);
\o
\c
\o /dev/null
CREATE TABLE plain_chk (id int PRIMARY KEY, qty int, per int GENERATED ALWAYS AS (100 / qty) VIRTUAL CHECK (per < 50));
INSERT INTO plain_chk VALUES (1, 4), (2, 5);
\o
\c
\o /dev/null
CREATE TABLE fork_chk (id int PRIMARY KEY, qty int, per int GENERATED ALWAYS AS (100 / qty) VIRTUAL CHECK (per < 50));
INSERT INTO fork_chk VALUES (1, 4), (2, 5);
\o
\c
\o /dev/null
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'par', 'kid', 'chk']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (3, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (3, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (4, 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (4, 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (5, 3) RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (5, 3) RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (6, 1) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (6, 1) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'main';
INSERT INTO chk VALUES (1, 10) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO plain_chk VALUES (1, 10) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING per;
\c
SET rowbranch.branch = 'main';
UPDATE chk SET qty = 2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
UPDATE plain_chk SET qty = 2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, per FROM chk ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, per FROM plain_chk ORDER BY id;
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (3, 1);
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (3, 1);
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (4, 0);
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (4, 0);
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (5, 3) RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (5, 3) RETURNING per;
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (2, 1) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (6, 1) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (6, 1) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'f';
INSERT INTO chk VALUES (1, 10) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork_chk VALUES (1, 10) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING per;
\c
SET rowbranch.branch = 'f';
UPDATE chk SET qty = 2 WHERE id = 5;
\c
SET rowbranch.branch = 'main';
UPDATE fork_chk SET qty = 2 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
SELECT id, qty, per FROM chk ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, per FROM fork_chk ORDER BY id;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET note = note WHERE id > 40;
\c
SET rowbranch.branch = 'f';
UPDATE kid SET w = w WHERE id > 6;
\c
SET rowbranch.branch = 'main';
DELETE FROM par WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM plain_par WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE par SET id = 104 WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE plain_par SET id = 104 WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE kid SET w = 5 WHERE id = 6 RETURNING id, bad;
\c
SET rowbranch.branch = 'main';
UPDATE plain_kid SET w = 5 WHERE id = 6 RETURNING id, bad;
\c
SET rowbranch.branch = 'main';
SELECT id, pid, w FROM kid ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, pid, w FROM plain_kid ORDER BY id;
\c
SET rowbranch.branch = 'f';
DELETE FROM par WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM fork_par WHERE id = 2 RETURNING id;
\c
SET rowbranch.branch = 'f';
UPDATE par SET id = 104 WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE fork_par SET id = 104 WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'f';
UPDATE kid SET w = 5 WHERE id = 6 RETURNING id, bad;
\c
SET rowbranch.branch = 'main';
UPDATE fork_kid SET w = 5 WHERE id = 6 RETURNING id, bad;
\c
SET rowbranch.branch = 'f';
SELECT id, pid, w FROM kid ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, pid, w FROM fork_kid ORDER BY id;
\c
SET rowbranch.branch = 'main';
UPDATE kid SET w = 3 WHERE id = 3 RETURNING bad;
\c
SET rowbranch.branch = 'main';
UPDATE plain_kid SET w = 3 WHERE id = 3 RETURNING bad;
\c
SET rowbranch.branch = 'f';
SELECT id, w, bad FROM kid WHERE id IN (3, 5) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, w, bad FROM fork_kid WHERE id IN (3, 5) ORDER BY id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE twin ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE fork ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'u' WHERE id = 28 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET note = 'u' WHERE id = 28 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'w' WHERE id = 44;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET note = 'w' WHERE id = 44;
\c
SET rowbranch.branch = 'main';
DELETE FROM shop WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM twin WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (104, 0, 'i') RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (104, 0, 'i') RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (105, 4, 'i') RETURNING id, per, shop;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (105, 4, 'i') RETURNING id, per, twin;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (106, 0, 'i') RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (106, 0, 'i') RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (57, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note, per;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (57, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note, per;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (58, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (58, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (59, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = 'x' WHERE excluded.qty = 0 RETURNING id, old.per, new.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (59, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = 'x' WHERE excluded.qty = 0 RETURNING id, old.per, new.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (2, 4, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (2, 4, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO shop (id, qty, note) VALUES (6, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO twin (id, qty, note) VALUES (6, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET qty = 10 WHERE id = 51 RETURNING old.per, new.per;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET qty = 10 WHERE id = 51 RETURNING old.per, new.per;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET id = 1016 WHERE id = 16 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET id = 1016 WHERE id = 16 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
WITH w AS (UPDATE shop SET note = 'cte' WHERE id = 20 RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
WITH w AS (UPDATE twin SET note = 'cte' WHERE id = 20 RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
WITH w AS (INSERT INTO shop (id, qty, note) VALUES (500, 0, 'w') RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
WITH w AS (INSERT INTO twin (id, qty, note) VALUES (500, 0, 'w') RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,0,c' WITH (FORMAT csv);
\c
SET rowbranch.branch = 'main';
COPY twin (id, qty, note) FROM PROGRAM 'echo 400,0,c' WITH (FORMAT csv);
\c
SET rowbranch.branch = 'main';
MERGE INTO shop t USING (VALUES (12), (300)) v(id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = 'm' WHEN NOT MATCHED THEN INSERT (id, qty, note) VALUES (v.id, 0, 'mi');
\c
SET rowbranch.branch = 'main';
MERGE INTO twin t USING (VALUES (12), (300)) v(id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = 'm' WHEN NOT MATCHED THEN INSERT (id, qty, note) VALUES (v.id, 0, 'mi');
\c
SET rowbranch.branch = 'main';
MERGE INTO shop t USING (VALUES (8)) v(id) ON t.id = v.id WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
MERGE INTO twin t USING (VALUES (8)) v(id) ON t.id = v.id WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET qty = 0 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET qty = 0 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'x' WHERE id = 24 RETURNING per;
\c
SET rowbranch.branch = 'main';
UPDATE twin SET note = 'x' WHERE id = 24 RETURNING per;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, note FROM shop WHERE qty = 0 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, note FROM twin WHERE qty = 0 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per FROM shop WHERE qty <> 0 AND id > 50 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per FROM twin WHERE qty <> 0 AND id > 50 ORDER BY id;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'u' WHERE id = 28 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET note = 'u' WHERE id = 28 RETURNING id, qty;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'w' WHERE id = 44;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET note = 'w' WHERE id = 44;
\c
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'main';
DELETE FROM fork WHERE id = 32 RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (104, 0, 'i') RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (104, 0, 'i') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (105, 4, 'i') RETURNING id, per, shop;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (105, 4, 'i') RETURNING id, per, fork;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (106, 0, 'i') RETURNING per;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (106, 0, 'i') RETURNING per;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (56, 0, 'dup') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (57, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note, per;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (57, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note, per;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (58, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (58, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (59, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = 'x' WHERE excluded.qty = 0 RETURNING id, old.per, new.qty;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (59, 0, 'e') ON CONFLICT (id) DO UPDATE SET note = 'x' WHERE excluded.qty = 0 RETURNING id, old.per, new.qty;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (2, 4, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (2, 4, 'e') ON CONFLICT (id) DO UPDATE SET note = excluded.per::text RETURNING id, note;
\c
SET rowbranch.branch = 'f';
INSERT INTO shop (id, qty, note) VALUES (6, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING id, note;
\c
SET rowbranch.branch = 'main';
INSERT INTO fork (id, qty, note) VALUES (6, 5, 'e') ON CONFLICT (id) DO UPDATE SET note = to_jsonb(excluded)::text RETURNING id, note;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET qty = 10 WHERE id = 51 RETURNING old.per, new.per;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET qty = 10 WHERE id = 51 RETURNING old.per, new.per;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET id = 1016 WHERE id = 16 RETURNING id, qty;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET id = 1016 WHERE id = 16 RETURNING id, qty;
\c
SET rowbranch.branch = 'f';
WITH w AS (UPDATE shop SET note = 'cte' WHERE id = 20 RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
WITH w AS (UPDATE fork SET note = 'cte' WHERE id = 20 RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'f';
WITH w AS (INSERT INTO shop (id, qty, note) VALUES (500, 0, 'w') RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'main';
WITH w AS (INSERT INTO fork (id, qty, note) VALUES (500, 0, 'w') RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'f';
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,0,c' WITH (FORMAT csv);
\c
SET rowbranch.branch = 'main';
COPY fork (id, qty, note) FROM PROGRAM 'echo 400,0,c' WITH (FORMAT csv);
\c
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (12), (300)) v(id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = 'm' WHEN NOT MATCHED THEN INSERT (id, qty, note) VALUES (v.id, 0, 'mi');
\c
SET rowbranch.branch = 'main';
MERGE INTO fork t USING (VALUES (12), (300)) v(id) ON t.id = v.id WHEN MATCHED THEN UPDATE SET note = 'm' WHEN NOT MATCHED THEN INSERT (id, qty, note) VALUES (v.id, 0, 'mi');
\c
SET rowbranch.branch = 'f';
MERGE INTO shop t USING (VALUES (8)) v(id) ON t.id = v.id WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'main';
MERGE INTO fork t USING (VALUES (8)) v(id) ON t.id = v.id WHEN MATCHED THEN DELETE;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET qty = 0 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET qty = 0 WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'f';
UPDATE shop SET note = 'x' WHERE id = 24 RETURNING per;
\c
SET rowbranch.branch = 'main';
UPDATE fork SET note = 'x' WHERE id = 24 RETURNING per;
\c
SET rowbranch.branch = 'f';
SELECT id, qty, note FROM shop WHERE qty = 0 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, qty, note FROM fork WHERE qty = 0 ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, per FROM shop WHERE qty <> 0 AND id > 50 ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per FROM fork WHERE qty <> 0 AND id > 50 ORDER BY id;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'm' WHERE id IN (3, 5, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
UPDATE twin SET note = 'm' WHERE id IN (3, 5, 7) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SELECT base_rel::text AS base, regexp_replace(base_rel::text, '_[0-9]+$', '_N') AS base_rel FROM rowbranch.enabled WHERE user_rel = 'shop'::regclass \gset
\echo :base_rel
\c
SET rowbranch.branch = 'main';
SELECT count(*) FROM :base WHERE id IN (3, 5, 7, 28);
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ADD COLUMN per2 int GENERATED ALWAYS AS (200 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE twin ADD COLUMN per2 int GENERATED ALWAYS AS (200 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
ALTER TABLE fork ADD COLUMN per2 int GENERATED ALWAYS AS (200 / qty) VIRTUAL;
\c
SET rowbranch.branch = 'main';
SELECT id, per2 FROM shop WHERE id IN (3, 5, 7) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per2 FROM twin WHERE id IN (3, 5, 7) ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, per2 FROM shop WHERE id IN (3, 5, 7) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per2 FROM fork WHERE id IN (3, 5, 7) ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT id, per2 FROM shop WHERE id = 28;
\c
SET rowbranch.branch = 'main';
SELECT id, per2 FROM fork WHERE id = 28;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN per SET EXPRESSION AS (1000 / qty);
\c
SET rowbranch.branch = 'main';
ALTER TABLE twin ALTER COLUMN per SET EXPRESSION AS (1000 / qty);
\c
SET rowbranch.branch = 'main';
ALTER TABLE fork ALTER COLUMN per SET EXPRESSION AS (1000 / qty);
\c
SET rowbranch.branch = 'f';
SELECT id, per FROM shop WHERE id IN (3, 5, 7, 51) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per FROM fork WHERE id IN (3, 5, 7, 51) ORDER BY id;
\c
SET rowbranch.branch = 'main';
UPDATE shop SET note = 'after' WHERE id IN (36, 40) RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
UPDATE twin SET note = 'after' WHERE id IN (36, 40) RETURNING id, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop ALTER COLUMN per TYPE bigint;
\c
SET rowbranch.branch = 'main';
ALTER TABLE twin ALTER COLUMN per TYPE bigint;
\c
SET rowbranch.branch = 'main';
ALTER TABLE fork ALTER COLUMN per TYPE bigint;
\c
SET rowbranch.branch = 'f';
SELECT id, per, pg_typeof(per) FROM shop WHERE id IN (3, 51) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT id, per, pg_typeof(per) FROM fork WHERE id IN (3, 51) ORDER BY id;
\c
SET rowbranch.branch = 'main';
ALTER TABLE shop DROP COLUMN qty CASCADE;
\c
SET rowbranch.branch = 'main';
ALTER TABLE twin DROP COLUMN qty CASCADE;
\c
SET rowbranch.branch = 'main';
SELECT * FROM shop WHERE id IN (3, 4, 104) ORDER BY id;
\c
SET rowbranch.branch = 'main';
SELECT * FROM twin WHERE id IN (3, 4, 104) ORDER BY id;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_virtual_writes;
