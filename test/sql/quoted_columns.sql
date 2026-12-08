\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE odd_on_main (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);
INSERT INTO odd_on_main (id, "Select", "x""y", "ünï", "order", "ID") SELECT k, 's' || k, k, 'ü' || k, k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE odd (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);
INSERT INTO odd (id, "Select", "x""y", "ünï", "order", "ID") SELECT k, 's' || k, k, 'ü' || k, k, k FROM generate_series(1, 6) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('odd');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE odd_on_f (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);
SET session_replication_role = replica;
INSERT INTO odd_on_f SELECT * FROM odd_on_main;
CREATE TABLE odd_on_base_of_f AS SELECT * FROM odd_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE odd_on_g (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);
SET session_replication_role = replica;
INSERT INTO odd_on_g SELECT * FROM odd_on_main;
CREATE TABLE odd_on_base_of_g AS SELECT * FROM odd_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO odd_on_main (id, "Select", "x""y") VALUES (20, 'new', 20) RETURNING *;
\c
SET client_min_messages = warning;
INSERT INTO odd (id, "Select", "x""y") VALUES (20, 'new', 20) RETURNING *;
\c
SET client_min_messages = warning;
UPDATE odd_on_main SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
UPDATE odd SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO odd_on_main (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd_on_main."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
INSERT INTO odd (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
DELETE FROM odd_on_main WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
DELETE FROM odd WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
SELECT "Select", "a b", "x""y" FROM odd_on_main WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
SELECT "Select", "a b", "x""y" FROM odd WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO odd_on_f (id, "Select", "x""y") VALUES (30, 'new', 30) RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO odd (id, "Select", "x""y") VALUES (30, 'new', 30) RETURNING *;
\c
SET client_min_messages = warning;
UPDATE odd_on_f SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE odd SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO odd_on_f (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd_on_f."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO odd (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
DELETE FROM odd_on_f WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM odd WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
SELECT "Select", "a b", "x""y" FROM odd_on_f WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT "Select", "a b", "x""y" FROM odd WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO odd_on_g (id, "Select", "x""y") VALUES (40, 'new', 40) RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO odd (id, "Select", "x""y") VALUES (40, 'new', 40) RETURNING *;
\c
SET client_min_messages = warning;
UPDATE odd_on_g SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE odd SET "a b" = "a b" + "order", "ünï" = upper("ünï") WHERE "ID" IN (1, 2) RETURNING id, "a b", "ünï" \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
INSERT INTO odd_on_g (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd_on_g."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO odd (id, "a b") VALUES (3, 1) ON CONFLICT (id) DO UPDATE SET "a b" = EXCLUDED."a b" + odd."a b" RETURNING id, "a b";
\c
SET client_min_messages = warning;
DELETE FROM odd_on_g WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM odd WHERE "order" = 4 RETURNING "Select", "x""y";
\c
SET client_min_messages = warning;
SELECT "Select", "a b", "x""y" FROM odd_on_g WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT "Select", "a b", "x""y" FROM odd WHERE "order" > 2 OR "order" IS NULL ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE odd_on_main ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);
ALTER TABLE odd_on_f ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);
ALTER TABLE odd_on_g ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE odd ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
CREATE UNIQUE INDEX "odd_on_main x y" ON odd_on_main ("x""y");
CREATE UNIQUE INDEX "odd_on_f x y" ON odd_on_f ("x""y");
CREATE UNIQUE INDEX "odd_on_g x y" ON odd_on_g ("x""y");
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX "odd x y" ON odd ("x""y");
\o
\c
SET client_min_messages = warning;
INSERT INTO odd_on_main (id, "a b") VALUES (50, 0);
\c
SET client_min_messages = warning;
INSERT INTO odd (id, "a b") VALUES (50, 0);
\c
SET client_min_messages = warning;
INSERT INTO odd_on_main (id, "x""y") VALUES (50, 1);
\c
SET client_min_messages = warning;
INSERT INTO odd (id, "x""y") VALUES (50, 1);
\c
SET client_min_messages = warning;
INSERT INTO odd_on_f (id, "a b") VALUES (60, 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO odd (id, "a b") VALUES (60, 0);
\c
SET client_min_messages = warning;
INSERT INTO odd_on_f (id, "x""y") VALUES (60, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO odd (id, "x""y") VALUES (60, 1);
\c
SET client_min_messages = warning;
INSERT INTO odd_on_g (id, "a b") VALUES (70, 0);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO odd (id, "a b") VALUES (70, 0);
\c
SET client_min_messages = warning;
INSERT INTO odd_on_g (id, "x""y") VALUES (70, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO odd (id, "x""y") VALUES (70, 1);
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_f b FULL JOIN odd_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'odd'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_g b FULL JOIN odd_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'odd'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE odd_on_m (id int PRIMARY KEY, "Select" text, "a b" int DEFAULT 7, "x""y" int, "ünï" text, "order" int, "ID" int);
ALTER TABLE odd_on_m ADD CONSTRAINT "a b positive" CHECK ("a b" > 0);
CREATE UNIQUE INDEX "odd_on_m x y" ON odd_on_m ("x""y");
SET session_replication_role = replica;
INSERT INTO odd_on_m SELECT * FROM odd_on_main;
CREATE TABLE odd_on_base_of_m AS SELECT * FROM odd_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO odd_on_m (id, "Select", "x""y") VALUES (80, 'new', 80) RETURNING *;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO odd (id, "Select", "x""y") VALUES (80, 'new', 80) RETURNING *;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_m b FULL JOIN odd_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_odd AS SELECT coalesce(b.id, o.id) AS id FROM odd_on_m b FULL JOIN odd_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM odd_on_main WHERE id IN (SELECT id FROM moved_odd);
INSERT INTO odd_on_main SELECT * FROM odd_on_m WHERE id IN (SELECT id FROM moved_odd);
DELETE FROM odd_on_m;
DELETE FROM odd_on_base_of_m;
INSERT INTO odd_on_m SELECT * FROM odd_on_main;
INSERT INTO odd_on_base_of_m SELECT * FROM odd_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM odd_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM odd r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_f b FULL JOIN odd_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'odd'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_g b FULL JOIN odd_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'odd'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM odd_on_m b FULL JOIN odd_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'odd'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE odd_on_main, odd, odd_on_f, odd_on_base_of_f, odd_on_g, odd_on_base_of_g, odd_on_m, odd_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
