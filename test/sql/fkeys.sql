\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text NOT NULL);
INSERT INTO authors VALUES (1, 'ann'), (2, 'bob');
INSERT INTO books VALUES (10, 1, 'a1');
SELECT rowbranch.enable('authors');
SELECT rowbranch.enable('books');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (11, 99, 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (11, 2, 'b1'); INSERT INTO books VALUES (12, NULL, 'anon');
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE authors SET id = 20 WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE books SET author_id = 99 WHERE id = 10;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (3, 'cy'); INSERT INTO books VALUES (13, 3, 'c1');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (14, 3, 'ghost');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO authors VALUES (4, 'dee');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (16, 4, 'x');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM books WHERE id = 11; DELETE FROM authors WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 2;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (15, 2, 'late');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
UPDATE books SET author_id = 3 WHERE id = 10; DELETE FROM authors WHERE id = 1;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('f');
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 4;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE authors, books;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
