\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE tickets (id int PRIMARY KEY, n int, val text);
CREATE TABLE early (id int PRIMARY KEY, n serial, val text);
INSERT INTO tickets VALUES (1, 101, 'x'), (2, 102, 'y');
INSERT INTO early (id, val) VALUES (1, 'x'), (2, 'y');
SELECT rowbranch.enable('tickets');
SELECT rowbranch.enable('early');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
CREATE SEQUENCE tickets_n_seq OWNED BY tickets.n;
ALTER TABLE tickets ALTER COLUMN n SET DEFAULT nextval('tickets_n_seq');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
INSERT INTO tickets (id, val) VALUES (10, 'a'), (11, 'b') RETURNING n \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tickets (id, val) VALUES (12, 'c') RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE early RESTART IDENTITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE tickets RESTART IDENTITY;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
TRUNCATE tickets RESTART IDENTITY;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
INSERT INTO tickets (id, val) VALUES (13, 'd') RETURNING n;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER SEQUENCE tickets_n_seq OWNED BY NONE;
CREATE SEQUENCE spare_seq;
ALTER SEQUENCE spare_seq OWNED BY tickets.val;
\o
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE tickets RESTART IDENTITY;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER SEQUENCE spare_seq OWNED BY NONE;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
TRUNCATE tickets RESTART IDENTITY;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
\o /dev/null
TRUNCATE tickets CONTINUE IDENTITY;
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM tickets;
\c
SET client_min_messages = warning;
INSERT INTO tickets (id, val) VALUES (14, 'e') RETURNING n;
\c
SET client_min_messages = warning;
DROP TABLE tickets, early;
DROP SEQUENCE IF EXISTS early_n_seq, tickets_n_seq, spare_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
