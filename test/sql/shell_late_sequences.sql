\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_late_sequences;
CREATE DATABASE rb_late_sequences;
\c rb_late_sequences :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE tickets (id int PRIMARY KEY, n int, m int);
CREATE TABLE early (id serial PRIMARY KEY, val text);
INSERT INTO early (val) VALUES ('a');
SELECT rowbranch.enable(t) FROM unnest(ARRAY['tickets', 'early']::regclass[]) t;
CREATE SEQUENCE tickets_n OWNED BY tickets.n;
ALTER TABLE tickets ALTER COLUMN n SET DEFAULT nextval('tickets_n');
CREATE SEQUENCE tickets_m;
ALTER TABLE tickets ALTER COLUMN m SET DEFAULT nextval('tickets_m');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO tickets (id) VALUES (1), (2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO tickets (id) VALUES (3);
\o
\c
SET rowbranch.branch = 'main';
TRUNCATE tickets RESTART IDENTITY;
\c
SET rowbranch.branch = 'f';
TRUNCATE tickets RESTART IDENTITY;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER SEQUENCE tickets_n OWNED BY NONE;
ALTER SEQUENCE tickets_m OWNED BY tickets.m;
\o
\c
SET rowbranch.branch = 'f';
TRUNCATE tickets RESTART IDENTITY;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER SEQUENCE tickets_m OWNED BY NONE;
\o
\c
SET rowbranch.branch = 'f';
TRUNCATE tickets RESTART IDENTITY;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET rowbranch.branch = 'main';
TRUNCATE tickets CONTINUE IDENTITY;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET rowbranch.branch = 'main';
INSERT INTO tickets (id) VALUES (4);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || n || ':' || m, ',' ORDER BY id) FROM tickets;
\c
SET rowbranch.branch = 'main';
TRUNCATE early RESTART IDENTITY;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || val, ',') FROM early;
\c
SET rowbranch.branch = 'f';
SELECT pg_get_serial_sequence('early', 'id'), nextval('early_id_seq');
\c
SET client_min_messages = warning;
\o /dev/null
ALTER SEQUENCE tickets_n OWNED BY tickets.n;
\o
\c
SET rowbranch.branch = 'main';
ALTER TABLE tickets DROP COLUMN m;
SELECT pg_get_serial_sequence('tickets', 'n');
\c
SET rowbranch.branch = 'main';
INSERT INTO tickets (id) VALUES (5) RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.disable(t) FROM unnest(ARRAY['tickets', 'early']::regclass[]) t;
\o
\c
SET rowbranch.branch = 'main';
SELECT pg_get_serial_sequence('early', 'id');
INSERT INTO early (val) VALUES ('b') RETURNING id;
\c
SET rowbranch.branch = 'main';
SELECT pg_get_serial_sequence('tickets', 'n');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_late_sequences;
