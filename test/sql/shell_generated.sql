\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_generated;
CREATE DATABASE rb_generated;
DROP ROLE IF EXISTS gen_writer;
\c rb_generated :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, next int GENERATED ALWAYS AS (a + 1) VIRTUAL);
INSERT INTO calc (id, a) VALUES (1, 10), (2, 20), (3, 30);
CREATE TABLE gap (id int PRIMARY KEY, junk int, name text, shout text GENERATED ALWAYS AS (upper(name)) STORED, len int GENERATED ALWAYS AS (length(name)));
ALTER TABLE gap DROP COLUMN junk;
INSERT INTO gap (id, name) VALUES (1, 'one');
CREATE TABLE tickets (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL);
INSERT INTO tickets (body) VALUES ('first'), ('second');
CREATE VIEW low AS SELECT id, a, twice AS doubled, next FROM calc WHERE id < 1000;
CREATE TABLE marks (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, c int NOT NULL, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, t int GENERATED ALWAYS AS (b + 1) STORED, u int GENERATED ALWAYS AS (c % 10) STORED, CONSTRAINT marks_t_key UNIQUE (t) DEFERRABLE);
CREATE UNIQUE INDEX marks_u ON marks ((u + 0)) WHERE u > 0;
INSERT INTO marks (id, a, b, c) SELECT k, k, k * 10, k FROM generate_series(1, 4) k;
CREATE TABLE keyed (id int GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a int NOT NULL, note text);
INSERT INTO keyed (a, note) SELECT k, 'n' || k FROM generate_series(1, 3) k;
CREATE TABLE lots (id int PRIMARY KEY, a int, s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE);
INSERT INTO lots (id, a) SELECT k, k FROM generate_series(1, 9) k;
CREATE TABLE picks (id int PRIMARY KEY, b int, r int GENERATED ALWAYS AS (b / 10) STORED);
INSERT INTO picks (id, b) VALUES (1, 20), (2, 40), (3, 990);
ALTER TABLE picks ADD FOREIGN KEY (r) REFERENCES lots (s) NOT VALID;
CREATE TABLE moves (id int PRIMARY KEY, r int REFERENCES lots (s) ON UPDATE CASCADE);
INSERT INTO moves VALUES (1, 12);
CREATE TABLE plain_picks (id int PRIMARY KEY, r int REFERENCES lots (s));
INSERT INTO plain_picks VALUES (1, 14);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['calc', 'gap', 'tickets', 'marks', 'keyed', 'lots', 'picks', 'moves']::regclass[]) t;
SELECT rowbranch.create_branch('f');
SELECT rowbranch.create_branch('f2');
\o
\c
SET rowbranch.branch = 'f';
INSERT INTO gap (id, name) VALUES (2, 'two') RETURNING shout, len;
\c
SET rowbranch.branch = 'f';
UPDATE gap SET name = 'uno' WHERE id = 1 RETURNING shout, len;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE calc SET a = 15 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE calc SET a = 11 WHERE id = 1;
UPDATE calc SET a = 21 WHERE id = 2;
\o
\c
SELECT old_row ->> 'twice', old_row ->> 'next' FROM rowbranch.diff('f') WHERE tbl = 'calc'::regclass AND pk ->> 'id' = '1';
\c
SELECT parent_row ->> 'twice', parent_row ->> 'next' FROM rowbranch.conflicts('f') WHERE tbl = 'calc'::regclass;
\c
SET rowbranch.branch = 'f2';
SELECT a, twice, next FROM calc WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f2';
UPDATE calc SET a = 25 WHERE id = 2;
\o
\c
SELECT old_row ->> 'twice', old_row ->> 'next', new_row ->> 'twice', new_row ->> 'next' FROM rowbranch.diff('f2') WHERE tbl = 'calc'::regclass;
\c
SET rowbranch.branch = 'f2';
UPDATE calc SET id = 30 WHERE id = 3 RETURNING id, twice, next;
SELECT string_agg(id || ':' || twice || ':' || next, ' ' ORDER BY id) FROM calc;
\c
SET rowbranch.branch = 'f2';
UPDATE calc SET a = a + 1 RETURNING twice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f2';
INSERT INTO calc (id, a) VALUES (1, 50), (7, 70) ON CONFLICT (id) DO UPDATE SET a = EXCLUDED.a RETURNING id, twice, next \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f2';
COPY calc (id, a) FROM STDIN;
8	80
\.
SELECT twice, next FROM calc WHERE id = 8;
\c
SET rowbranch.branch = 'f2';
COPY calc FROM STDIN;
9	90
\.
SELECT twice, next FROM calc WHERE id = 9;
\c
SET rowbranch.branch = 'f2';
COPY calc (id, a, twice) FROM STDIN;
10	1	2
\.
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'f2');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE calc SET a = 9 WHERE id = 8;
\o
\c
SELECT rowbranch.merge('g');
\c
SET rowbranch.branch = 'f2';
SELECT twice, next FROM calc WHERE id = 8;
\c
SELECT string_agg(id || ':' || twice || ':' || next, ' ' ORDER BY id) FROM calc;
\c
SET client_min_messages = warning;
\o /dev/null
PREPARE put (int, int) AS INSERT INTO calc (id, a) VALUES ($1, $2) RETURNING twice;
EXECUTE put(40, 4);
SET rowbranch.branch = 'f';
EXECUTE put(41, 5);
EXECUTE put(42, 6);
\o
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || twice, ' ' ORDER BY id) FROM calc WHERE id >= 40;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE ROLE gen_writer;
GRANT SELECT, INSERT, UPDATE ON calc, tickets TO gen_writer;
\o
\c
SET rowbranch.branch = 'f';
SET ROLE gen_writer;
INSERT INTO calc (id, a) VALUES (50, 5) RETURNING twice, next;
INSERT INTO tickets (body) VALUES ('role') RETURNING body;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE tickets SET body = 'f-first' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE tickets SET body = 'main-second' WHERE id = 2;
\o
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || body, ' ' ORDER BY id) FROM tickets WHERE id <= 2;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('h');
\o
\c
SET rowbranch.branch = 'h';
UPDATE tickets SET id = DEFAULT WHERE id = 2 RETURNING id > 3;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'h';
INSERT INTO tickets (body) VALUES ('on-h');
\o
\c
SELECT rowbranch.merge('h');
SELECT string_agg(body, ' ' ORDER BY body), count(DISTINCT id) FROM tickets;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a, twice) VALUES (90, 1, 2);
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a, next) VALUES (90, 1, NULL);
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a, twice) VALUES (90, 1, DEFAULT), (91, 2, DEFAULT) RETURNING twice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a, twice) VALUES (92, 1, DEFAULT), (93, 2, 4);
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a, twice) SELECT 92, 1, 2;
\c
SET rowbranch.branch = 'f';
UPDATE calc SET next = 1 WHERE id = 90;
\c
SET rowbranch.branch = 'f';
UPDATE calc SET twice = DEFAULT, a = 5 WHERE id = 90 RETURNING twice;
\c
SET rowbranch.branch = 'f';
INSERT INTO calc (id, a) VALUES (90, 1) ON CONFLICT (id) DO UPDATE SET twice = 1;
\c
SET rowbranch.branch = 'f';
MERGE INTO calc c USING (SELECT 90 AS id) s ON c.id = s.id WHEN MATCHED THEN UPDATE SET twice = 1;
\c
SET rowbranch.branch = 'f';
WITH w AS (INSERT INTO calc (id, a, twice) VALUES (94, 1, 2) RETURNING id) SELECT * FROM w;
\c
SET rowbranch.branch = 'f';
EXPLAIN INSERT INTO calc (id, a, twice) VALUES (94, 1, 2);
\c
SET client_min_messages = warning;
\o /dev/null
CREATE FUNCTION put_twice() RETURNS void LANGUAGE plpgsql AS $$ BEGIN INSERT INTO calc (id, a, twice) VALUES (95, 1, 2); END $$;
\o
\c
SET rowbranch.branch = 'f';
SELECT put_twice();
\c
SET rowbranch.branch = 'f';
INSERT INTO low (id, a) VALUES (96, 6) RETURNING doubled, next;
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
UPDATE low SET doubled = 1 WHERE id = 96;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
INSERT INTO tickets (id, body) VALUES (500, 'x');
\c
SET rowbranch.branch = 'f';
INSERT INTO tickets (id, body) OVERRIDING SYSTEM VALUE VALUES (500, 'sys') RETURNING id;
\c
SET rowbranch.branch = 'f';
INSERT INTO tickets (id, body) OVERRIDING USER VALUE VALUES (501, 'u1'), (DEFAULT, 'u2') RETURNING id < 500 \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO tickets (id, body) OVERRIDING USER VALUE SELECT 502, 'u3' RETURNING id < 500;
\c
SET rowbranch.branch = 'f';
UPDATE tickets SET id = 600 WHERE id = 1;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('u');
\o
\c
SET rowbranch.branch = 'u';
UPDATE marks SET a = 2 WHERE id = 3;
\c
SET rowbranch.branch = 'u';
UPDATE marks SET b = 20 WHERE id = 3;
\c
SET rowbranch.branch = 'u';
BEGIN;
SET CONSTRAINTS marks_t_key DEFERRED;
UPDATE marks SET b = 20 WHERE id = 3;
COMMIT;
\c
SET rowbranch.branch = 'main';
UPDATE marks SET b = 20 WHERE id = 3;
\c
SET rowbranch.branch = 'u';
BEGIN;
SET CONSTRAINTS marks_t_key DEFERRED;
UPDATE marks SET b = 20 WHERE id = 1;
UPDATE marks SET b = 10 WHERE id = 2;
COMMIT;
SELECT string_agg(id || ':' || t, ' ' ORDER BY id) FROM marks;
\c
SET rowbranch.branch = 'u';
UPDATE marks SET c = 14 WHERE id = 3;
\c
SET rowbranch.branch = 'u';
UPDATE marks SET a = 50 WHERE id = 1 RETURNING s;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('uu', 'u');
\o
\c
SET rowbranch.branch = 'uu';
UPDATE marks SET a = 50 WHERE id = 2;
\c
SET rowbranch.branch = 'uu';
UPDATE marks SET a = 1 WHERE id = 2 RETURNING s;
\c
SET rowbranch.branch = 'u';
UPDATE keyed SET a = 2 WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET a = 2 WHERE id = 6;
\c
SET rowbranch.branch = 'u';
UPDATE keyed SET a = 7 WHERE id = 6 RETURNING id;
SELECT string_agg(id || note, ' ' ORDER BY id) FROM keyed;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k');
\o
\c
SET rowbranch.branch = 'main';
UPDATE lots SET a = 50 WHERE id = 1;
\c
SET rowbranch.branch = 'k';
UPDATE lots SET a = 50 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE picks SET b = 30 WHERE id = 1;
\c
SET rowbranch.branch = 'k';
UPDATE picks SET b = 30 WHERE id = 1;
\c
SET rowbranch.branch = 'k';
UPDATE picks SET b = 991 WHERE id = 3 RETURNING r;
\c
SET rowbranch.branch = 'k';
UPDATE lots SET a = 50 WHERE id = 7;
\c
SET rowbranch.branch = 'k';
UPDATE lots SET a = 56 WHERE id = 6;
SELECT r FROM moves;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM picks WHERE id = 2;
UPDATE lots SET a = 100 WHERE id = 2;
\o
\c
SET rowbranch.branch = 'k';
UPDATE lots SET a = 50 WHERE id = 2;
\c
SET rowbranch.branch = 'k';
UPDATE picks SET b = 60 WHERE id = 1;
UPDATE lots SET a = 51 WHERE id = 1 RETURNING s;
UPDATE picks SET b = 1020 WHERE id = 1 RETURNING r;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
DELETE FROM lots WHERE id = 8;
UPDATE lots SET a = 8 WHERE id = 9;
INSERT INTO moves VALUES (2, 16);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('kk', 'k');
\o
\c
SET rowbranch.branch = 'kk';
UPDATE lots SET a = 52 WHERE id = 1;
\c
SET rowbranch.branch = 'kk';
INSERT INTO lots (id, a) VALUES (8, 80) ON CONFLICT (id) DO UPDATE SET a = excluded.a;
SELECT r FROM moves WHERE id = 2;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
BEGIN;
UPDATE lots SET a = a + 30 WHERE id = 4;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
UPDATE lots SET a = a + 30 WHERE id = 4 RETURNING a;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
BEGIN;
UPDATE picks SET b = b + 1 WHERE id = 1;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
UPDATE picks SET b = b + 1 WHERE id = 1 RETURNING b;
\o
\c :"testdb" :"boot"
DROP DATABASE rb_generated;
DROP ROLE gen_writer;
\c :"testdb" :"boot"
SET client_min_messages = warning;
