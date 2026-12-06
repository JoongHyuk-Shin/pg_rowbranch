\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE books (id int PRIMARY KEY, author_id int REFERENCES authors (id), title text NOT NULL);
INSERT INTO authors VALUES (1, 'ann'), (2, 'bob'), (3, 'cat'), (4, 'dan');
INSERT INTO books VALUES (10, 1, 'first');
SELECT rowbranch.enable('authors');
SELECT rowbranch.enable('books');
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO authors VALUES (5, 'eve'); INSERT INTO books VALUES (15, 5, 'by eve');
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
INSERT INTO books VALUES (11, 2, 'on g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 2;
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('g');
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('g');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE books SET author_id = 1 WHERE id = 11;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
DELETE FROM authors WHERE id = 3;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (12, 3, 'on main');
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('g');
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('g');
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM books WHERE id = 12;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE authors SET id = 40 WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (13, 4, 'refers to 4');
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('g');
\o
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.diff('g');
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
UPDATE authors SET id = 4 WHERE id = 40;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, author_id, title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
SELECT count(*) FROM books b WHERE author_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM authors a WHERE a.id = b.author_id);
\c
SET client_min_messages = warning;
DROP TABLE authors, books;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
