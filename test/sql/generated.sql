\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE calc (id int PRIMARY KEY, a int NOT NULL, twice int GENERATED ALWAYS AS (a * 2) STORED, next int GENERATED ALWAYS AS (a + 1) VIRTUAL);
CREATE TABLE tickets (id int GENERATED ALWAYS AS IDENTITY PRIMARY KEY, body text NOT NULL);
INSERT INTO calc (id, a) VALUES (1, 10), (2, 20);
INSERT INTO tickets (body) VALUES ('first');
SELECT rowbranch.enable('calc');
SELECT rowbranch.enable('tickets');
\o
\c
SET client_min_messages = warning;
INSERT INTO calc (id, a) VALUES (3, 30) RETURNING id, a, twice, next;
\c
SET client_min_messages = warning;
SELECT id, a, twice, next FROM calc ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE calc SET a = 15 WHERE id = 1 RETURNING id, a, twice, next;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM calc WHERE id = 2; INSERT INTO calc (id, a) VALUES (4, 40);
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, a, twice, next FROM calc ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, a, twice, next FROM calc ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id FROM calc WHERE twice = 80 OR next = 16 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id FROM calc WHERE twice = 80 OR next = 16 ORDER BY id;
\c
SET client_min_messages = warning;
SELECT pk ->> 'id', op, coalesce(old_row ->> 'twice', '-'), coalesce(new_row ->> 'twice', '-') FROM rowbranch.diff('f') WHERE tbl::text = 'calc' ORDER BY 1;
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE calc SET a = 31 WHERE id = 3;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, a, twice, next FROM calc ORDER BY id;
\c
SET client_min_messages = warning;
INSERT INTO tickets (body) VALUES ('second') RETURNING id, body;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO tickets (body) VALUES ('on-f') RETURNING id, body;
\c
SET client_min_messages = warning;
INSERT INTO tickets (body) VALUES ('third') RETURNING id, body;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE tickets SET body = 'edited' WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT body FROM tickets ORDER BY body;
\c
SET client_min_messages = warning;
SELECT body FROM tickets ORDER BY body;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM tickets WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT body FROM tickets ORDER BY body;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT body FROM tickets ORDER BY body;
\c
SET client_min_messages = warning;
DROP TABLE calc, tickets;
DROP SEQUENCE IF EXISTS tickets_id_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
