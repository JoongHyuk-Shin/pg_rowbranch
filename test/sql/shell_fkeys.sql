\set VERBOSITY sqlstate
SET client_min_messages = warning;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE p (id int PRIMARY KEY, z int, UNIQUE (id, z));
INSERT INTO p VALUES (1, 1);
CREATE TABLE c (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL);
CREATE TABLE d (id int PRIMARY KEY, p int, z int, FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE e (id int PRIMARY KEY, p int, z int);
INSERT INTO e VALUES (1, 1, NULL);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.enable('p');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO c VALUES (1, 1, NULL);
\c
SET client_min_messages = warning;
INSERT INTO c VALUES (2, NULL, NULL) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
ALTER TABLE e ADD FOREIGN KEY (p, z) REFERENCES p (id, z) MATCH FULL;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('d');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO d VALUES (1, NULL, 1);
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO d VALUES (1, NULL, 1);
UPDATE d SET z = NULL WHERE id = 1;
COMMIT;
SELECT count(*) FROM d;
\c
SET client_min_messages = warning;
SELECT rowbranch.drop_branch('f') \g /dev/null
DROP TABLE c, d, e;
DROP TABLE p;
\c
SET client_min_messages = warning;
CREATE TABLE authors (id bigint PRIMARY KEY, email text UNIQUE, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text);
INSERT INTO authors VALUES (1, 'a@x', 'ann'), (2, 'b@x', 'bob'), (3, 'c@x', 'cy');
INSERT INTO books VALUES (10, 1, 'a1'), (11, 2, 'b1');
CREATE TABLE notes (id int PRIMARY KEY, author_id int REFERENCES authors (id) ON DELETE RESTRICT ON UPDATE RESTRICT, body text);
INSERT INTO notes VALUES (1, 1, 'n');
CREATE TABLE mails (id int PRIMARY KEY, email text REFERENCES authors (email));
INSERT INTO mails VALUES (1, 'b@x');
CREATE TABLE plain (id int PRIMARY KEY, author_id int REFERENCES authors (id));
INSERT INTO plain VALUES (1, 3);
\o /dev/null
SELECT rowbranch.enable('books');
SELECT rowbranch.enable('notes');
SELECT rowbranch.enable('mails');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO books VALUES (12, 9, 'x');
\c
SET client_min_messages = warning;
SELECT rowbranch.enable('authors') \g /dev/null
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_constraint WHERE contype = 'f' AND connamespace = 'rowbranch'::regnamespace AND conrelid <> ALL (ARRAY['rowbranch.branch_list', 'rowbranch.branch_names']::regclass[]);
\c
SET client_min_messages = warning;
SELECT count(*) FROM pg_trigger WHERE tgrelid = 'plain'::regclass AND NOT tgisinternal;
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('f') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (13, 7, 'x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (13, 2, 'x');
SELECT count(*) FROM books;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO mails VALUES (2, 'z@x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE authors SET email = 'b2@x' WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE authors SET id = 3 - id WHERE id IN (1, 2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM notes;
UPDATE authors SET id = 3 - id WHERE id IN (1, 2);
SELECT string_agg(id || name, ' ' ORDER BY id) FROM authors WHERE id < 3;
\c
SET client_min_messages = warning;
INSERT INTO plain VALUES (2, 2);
SELECT count(*) FROM plain;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (5, 'e@x', 'eve');
\c
SET client_min_messages = warning;
INSERT INTO authors VALUES (6, 'f@x', 'fay');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO plain VALUES (3, 5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO plain VALUES (3, 6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE plain SET author_id = 6 WHERE id = 1;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM authors WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
DELETE FROM authors WHERE id = 6;
SELECT count(*) FROM authors WHERE id = 6;
\c
SET client_min_messages = warning;
ALTER TABLE plain RENAME TO plain2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
INSERT INTO plain2 VALUES (4, 5);
\c
SET client_min_messages = warning;
DROP TABLE plain2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 5;
SELECT count(*) FROM authors WHERE id = 5;
\c
SET client_min_messages = warning;
CREATE TABLE staff (id int PRIMARY KEY, boss int REFERENCES staff (id));
INSERT INTO staff VALUES (1, NULL), (2, 1);
CREATE TABLE pair_p (a int, b int, PRIMARY KEY (a, b));
CREATE TABLE pair_c (id int PRIMARY KEY, a int, b int, FOREIGN KEY (a, b) REFERENCES pair_p);
INSERT INTO pair_p VALUES (1, 1);
INSERT INTO pair_c VALUES (1, 1, 1), (2, 1, NULL);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
SELECT rowbranch.enable('staff');
SELECT rowbranch.enable('pair_p');
SELECT rowbranch.enable('pair_c');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO staff VALUES (4, 3), (3, 2);
SELECT count(*) FROM staff;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO staff VALUES (5, 9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM staff WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM staff WHERE id IN (3, 4);
SELECT count(*) FROM staff;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pair_c VALUES (3, 1, 2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
INSERT INTO pair_c VALUES (3, 9, NULL);
SELECT count(*) FROM pair_c;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
DELETE FROM pair_p;
\c
SET client_min_messages = warning;
CREATE TABLE m_a (id int PRIMARY KEY);
CREATE TABLE m_b (id int PRIMARY KEY, a int REFERENCES m_a (id));
INSERT INTO m_a VALUES (1), (2);
CREATE TABLE m_plain (id int PRIMARY KEY, a int REFERENCES m_a (id));
INSERT INTO m_plain VALUES (1, 2);
\o /dev/null
SELECT rowbranch.drop_branch('g');
SELECT rowbranch.enable('m_a');
SELECT rowbranch.enable('m_b');
SELECT rowbranch.create_branch('h');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'h';
DELETE FROM m_a WHERE id = 1;
\c
SET client_min_messages = warning;
INSERT INTO m_b VALUES (1, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.conflicts('h');
\c
SET client_min_messages = warning;
SELECT string_agg(id::text, ' ' ORDER BY id) FROM m_a;
\c
SET client_min_messages = warning;
UPDATE m_b SET a = 2 WHERE id = 1;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('h');
\c
SET client_min_messages = warning;
INSERT INTO m_a VALUES (3), (4);
INSERT INTO pair_p VALUES (2, 2);
\o /dev/null
SELECT rowbranch.create_branch('k');
SELECT rowbranch.create_branch('k2', 'k');
SELECT rowbranch.create_branch('r');
SELECT rowbranch.create_branch('pq');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k2';
INSERT INTO m_b VALUES (6, 3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k';
DELETE FROM m_a WHERE id = 3;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('k2');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'k2';
UPDATE m_b SET a = 2 WHERE id = 6;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k2');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'pq';
INSERT INTO pair_c VALUES (7, 2, 2);
\c
SET client_min_messages = warning;
DELETE FROM pair_p WHERE a = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('pq');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'pq';
UPDATE pair_c SET b = NULL WHERE id = 7;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('pq');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'r';
DELETE FROM m_a WHERE id = 4;
\c
SET client_min_messages = warning;
SET session_replication_role = replica;
INSERT INTO m_plain VALUES (5, 4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('r');
\c
SET client_min_messages = warning;
DELETE FROM m_plain WHERE id = 5;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('r');
\c
SET client_min_messages = warning;
SELECT rowbranch.create_branch('em') \g /dev/null
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'em';
UPDATE authors SET email = 'c2@x' WHERE id = 3;
\c
SET client_min_messages = warning;
INSERT INTO mails VALUES (3, 'c@x');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('em');
\c
SET client_min_messages = warning;
DELETE FROM mails WHERE id = 3;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('em');
\c
SET client_min_messages = warning;
DROP TABLE m_plain, m_b, m_a, pair_c, pair_p, staff, mails, notes, books, authors;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
