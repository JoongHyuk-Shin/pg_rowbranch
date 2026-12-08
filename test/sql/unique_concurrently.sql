\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE users_on_main (id int PRIMARY KEY, email text NOT NULL, n int);
INSERT INTO users_on_main SELECT k, 'u' || k || '@x', k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE users (id int PRIMARY KEY, email text NOT NULL, n int);
INSERT INTO users SELECT k, 'u' || k || '@x', k FROM generate_series(1, 8) k;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('users');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE users_on_f (id int PRIMARY KEY, email text NOT NULL, n int);
SET session_replication_role = replica;
INSERT INTO users_on_f SELECT * FROM users_on_main;
CREATE TABLE users_on_base_of_f AS SELECT * FROM users_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f', 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE users_on_g (id int PRIMARY KEY, email text NOT NULL, n int);
SET session_replication_role = replica;
INSERT INTO users_on_g SELECT * FROM users_on_main;
CREATE TABLE users_on_base_of_g AS SELECT * FROM users_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g', 'main');
\o
\c
SET client_min_messages = warning;
UPDATE users_on_f SET email = 'u2@x' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET email = 'u2@x' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_main_email_u ON users_on_main (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_f_email_u ON users_on_f (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_email_u ON users (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX IF EXISTS users_on_main_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX IF EXISTS users_on_f_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX IF EXISTS users_on_g_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP INDEX IF EXISTS users_email_u;
\o
\c
SET client_min_messages = warning;
UPDATE users_on_f SET email = 'u1@x' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET email = 'u1@x' WHERE id = 1 RETURNING id;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_main_email_u ON users_on_main (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_f_email_u ON users_on_f (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_g_email_u ON users_on_g (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_email_u ON users (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_main_email_u ON users_on_main (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_email_u ON users (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_on_main_email_u ON users_on_main (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_on_f_email_u ON users_on_f (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_on_g_email_u ON users_on_g (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_email_u ON users (email);
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_main_big_n ON users_on_main (n) WHERE n > 1000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_f_big_n ON users_on_f (n) WHERE n > 1000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_on_g_big_n ON users_on_g (n) WHERE n > 1000;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE UNIQUE INDEX CONCURRENTLY users_big_n ON users (n) WHERE n > 1000;
\o
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (100, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (100, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (100, 'new100@x', 100) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (100, 'new100@x', 100) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_main SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (100 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_main.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (100 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (100 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (100 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_main WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (100 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (100 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_main SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_main_id_n ON users_on_main (id, n);
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (110, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (110, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (110, 'new110@x', 110) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (110, 'new110@x', 110) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_f SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (110 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_f.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (110 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (110 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (110 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_f WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (110 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (110 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_f SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_f_id_n ON users_on_f (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (120, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (120, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (120, 'new120@x', 120) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (120, 'new120@x', 120) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_g SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (120 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_g.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (120 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (120 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (120 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (120 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (120 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_g SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_g_id_n ON users_on_g (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_f b FULL JOIN users_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_g b FULL JOIN users_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
REINDEX INDEX CONCURRENTLY users_on_main_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
REINDEX INDEX CONCURRENTLY users_on_f_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
REINDEX INDEX CONCURRENTLY users_on_g_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
REINDEX INDEX CONCURRENTLY users_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE users_on_main ADD CONSTRAINT users_on_main_email_key UNIQUE USING INDEX users_on_main_email_u;
ALTER TABLE users_on_f ADD CONSTRAINT users_on_f_email_key UNIQUE USING INDEX users_on_f_email_u;
ALTER TABLE users_on_g ADD CONSTRAINT users_on_g_email_key UNIQUE USING INDEX users_on_g_email_u;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE users ADD CONSTRAINT users_email_key UNIQUE USING INDEX users_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE users_on_main ADD CONSTRAINT users_on_main_email_key UNIQUE USING INDEX users_on_main_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE users ADD CONSTRAINT users_email_key UNIQUE USING INDEX users_email_u;
\o
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE users_on_main ADD CONSTRAINT users_on_main_n_key UNIQUE USING INDEX users_on_main_big_n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE users ADD CONSTRAINT users_n_key UNIQUE USING INDEX users_big_n;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE users_on_k (id int PRIMARY KEY, email text NOT NULL, n int);
DROP INDEX IF EXISTS users_on_k_email_u;
CREATE UNIQUE INDEX CONCURRENTLY users_on_k_email_u ON users_on_k (email);
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_on_k_email_u ON users_on_k (email);
CREATE UNIQUE INDEX CONCURRENTLY users_on_k_big_n ON users_on_k (n) WHERE n > 1000;
REINDEX INDEX CONCURRENTLY users_on_k_email_u;
ALTER TABLE users_on_k ADD CONSTRAINT users_on_k_email_key UNIQUE USING INDEX users_on_k_email_u;
SET session_replication_role = replica;
INSERT INTO users_on_k SELECT * FROM users_on_f;
CREATE TABLE users_on_base_of_k AS SELECT * FROM users_on_f;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k', 'f');
\o
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (300, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (300, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (300, 'new300@x', 300) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (300, 'new300@x', 300) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_main SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (300 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_main.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (300 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (300 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (300 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_main WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (300 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (300 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_main SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_main_id_n ON users_on_main (id, n);
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_main VALUES (350, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_on_main_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users VALUES (350, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (310, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (310, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (310, 'new310@x', 310) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (310, 'new310@x', 310) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_f SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (310 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_f.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (310 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (310 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (310 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_f WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (310 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (310 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_f SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_f_id_n ON users_on_f (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_f VALUES (351, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_on_f_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO users VALUES (351, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (320, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (320, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (320, 'new320@x', 320) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (320, 'new320@x', 320) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_g SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (320 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_g.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (320 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (320 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (320 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_g WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (320 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (320 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_g SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_g_id_n ON users_on_g (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_g VALUES (352, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_on_g_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO users VALUES (352, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (330, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (330, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (330, 'new330@x', 330) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (330, 'new330@x', 330) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_k SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (330 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_k.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (330 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (330 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (330 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_k WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (330 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (330 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_k SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_k_id_n ON users_on_k (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
INSERT INTO users_on_k VALUES (353, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_on_k_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
INSERT INTO users VALUES (353, 'u3@x', 0) ON CONFLICT ON CONSTRAINT users_email_key DO UPDATE SET n = -1 RETURNING id, n;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_f b FULL JOIN users_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_g b FULL JOIN users_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_k b FULL JOIN users_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
\o /dev/null
BEGIN;
ALTER TABLE users_on_main DROP CONSTRAINT users_on_main_email_key;
ALTER TABLE users_on_f DROP CONSTRAINT users_on_f_email_key;
ALTER TABLE users_on_g DROP CONSTRAINT users_on_g_email_key;
ALTER TABLE users_on_k DROP CONSTRAINT users_on_k_email_key;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE users DROP CONSTRAINT users_email_key;
\o
\c
SET client_min_messages = warning;
UPDATE users_on_g SET email = 'same@x' WHERE id IN (2, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
UPDATE users SET email = 'same@x' WHERE id IN (2, 3) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE users_on_m (id int PRIMARY KEY, email text NOT NULL, n int);
DROP INDEX IF EXISTS users_on_m_email_u;
CREATE UNIQUE INDEX CONCURRENTLY users_on_m_email_u ON users_on_m (email);
CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS users_on_m_email_u ON users_on_m (email);
CREATE UNIQUE INDEX CONCURRENTLY users_on_m_big_n ON users_on_m (n) WHERE n > 1000;
REINDEX INDEX CONCURRENTLY users_on_m_email_u;
ALTER TABLE users_on_m ADD CONSTRAINT users_on_m_email_key UNIQUE USING INDEX users_on_m_email_u;
ALTER TABLE users_on_m DROP CONSTRAINT users_on_m_email_key;
SET session_replication_role = replica;
INSERT INTO users_on_m SELECT * FROM users_on_main;
CREATE TABLE users_on_base_of_m AS SELECT * FROM users_on_main;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('m', 'main');
\o
\c
SET client_min_messages = warning;
INSERT INTO users_on_m VALUES (500, 'u3@x', 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO users VALUES (500, 'u3@x', 1);
\c
SET client_min_messages = warning;
INSERT INTO users_on_m VALUES (500, 'new500@x', 500) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO users VALUES (500, 'new500@x', 500) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_m SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE users SET email = 'u4@x' WHERE id = 5;
\c
SET client_min_messages = warning;
INSERT INTO users_on_m VALUES (500 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users_on_m.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO users VALUES (500 + 1, 'u6@x', 0) ON CONFLICT (email) DO UPDATE SET n = users.n + 100 RETURNING id, n;
\c
SET client_min_messages = warning;
INSERT INTO users_on_m VALUES (500 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO users VALUES (500 + 1, 'u7@x', 0) ON CONFLICT DO NOTHING RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM users_on_m WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
DELETE FROM users WHERE id = 8 RETURNING id;
\c
SET client_min_messages = warning;
INSERT INTO users_on_m VALUES (500 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
INSERT INTO users VALUES (500 + 2, 'u8@x', 8) RETURNING id;
\c
SET client_min_messages = warning;
UPDATE users_on_m SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
UPDATE users SET n = n + 3 WHERE id = 4 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_on_m_id_n ON users_on_m (id, n);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
BEGIN; CREATE UNIQUE INDEX CONCURRENTLY users_id_n ON users (id, n);
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_m b FULL JOIN users_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
SET session_replication_role = replica;
CREATE TEMP TABLE moved_users AS SELECT coalesce(b.id, o.id) AS id FROM users_on_m b FULL JOIN users_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o);
DELETE FROM users_on_main WHERE id IN (SELECT id FROM moved_users);
INSERT INTO users_on_main SELECT * FROM users_on_m WHERE id IN (SELECT id FROM moved_users);
DELETE FROM users_on_m;
DELETE FROM users_on_base_of_m;
INSERT INTO users_on_m SELECT * FROM users_on_main;
INSERT INTO users_on_base_of_m SELECT * FROM users_on_main;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('m');
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_main r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_f r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_g r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_k r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT to_jsonb(r) FROM users_on_m r ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'm';
SELECT to_jsonb(r) FROM users r ORDER BY id;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_f b FULL JOIN users_on_base_of_f o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('f') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_g b FULL JOIN users_on_base_of_g o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('g') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_k b FULL JOIN users_on_base_of_k o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('k') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
SELECT coalesce(b.id, o.id), CASE WHEN o.id IS NULL THEN 'insert' WHEN b.id IS NULL THEN 'delete' ELSE 'update' END FROM users_on_m b FULL JOIN users_on_base_of_m o ON b.id = o.id WHERE b.id IS NULL OR o.id IS NULL OR to_jsonb(b) IS DISTINCT FROM to_jsonb(o) ORDER BY 1;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op FROM rowbranch.diff('m') WHERE tbl = 'users'::regclass ORDER BY (pk ->> 'id')::int;
\c
SET client_min_messages = warning;
DROP TABLE users_on_main, users, users_on_f, users_on_base_of_f, users_on_g, users_on_base_of_g, users_on_k, users_on_base_of_k, users_on_m, users_on_base_of_m;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
