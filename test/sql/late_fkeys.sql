\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text NOT NULL);
CREATE TABLE books (id int PRIMARY KEY, author_id int, title text NOT NULL);
INSERT INTO authors VALUES (1, 'ann'), (2, 'bob');
INSERT INTO books VALUES (10, 1, 'a1');
SELECT rowbranch.enable('authors');
SELECT rowbranch.enable('books');
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO books VALUES (11, 99, 'ghost'); -- before the key
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE books ADD CONSTRAINT books_author_fkey FOREIGN KEY (author_id) REFERENCES authors (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (12, 98, 'still free'); -- before the key
DELETE FROM books WHERE id = 12; -- before the key
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM books WHERE id = 11; -- before the key
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE books ADD CONSTRAINT books_author_fkey FOREIGN KEY (author_id) REFERENCES authors (id);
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
DELETE FROM authors WHERE id = 2;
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
\o /dev/null
SELECT rowbranch.merge('f');
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM books WHERE id = 11;
\o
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
INSERT INTO books VALUES (14, 4, 'main only'); INSERT INTO authors VALUES (6, 'fay');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE reviews (id int PRIMARY KEY, author_id int REFERENCES authors (id), body text);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO reviews VALUES (1, 4, 'r4');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (5, 'eve');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO reviews VALUES (3, 5, 'r5');
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO reviews VALUES (2, 6, 'r6');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
INSERT INTO reviews VALUES (2, 6, 'r6');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM authors WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM authors WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
UPDATE reviews SET author_id = 6 WHERE id = 1;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
DELETE FROM authors WHERE id = 4;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE ratings (id int PRIMARY KEY, book_id int, stars int);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO ratings VALUES (1, 13, 5);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO ratings VALUES (2, 14, 1); -- before the key
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE ratings ADD CONSTRAINT ratings_book_fkey FOREIGN KEY (book_id) REFERENCES books (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM ratings WHERE id = 2; -- before the key
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE ratings ADD CONSTRAINT ratings_book_fkey FOREIGN KEY (book_id) REFERENCES books (id);
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO ratings VALUES (3, 14, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM books WHERE id = 13;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM books WHERE id = 13;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT * FROM reviews;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT * FROM ratings;
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE ratings DROP CONSTRAINT ratings_book_fkey;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO ratings VALUES (3, 14, 2);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM books WHERE id = 13;
\o
\c
SET client_min_messages = warning;
\o /dev/null
ALTER TABLE books DROP CONSTRAINT books_author_fkey;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (17, 99, 'free');
\o
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE reviews;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
DELETE FROM authors WHERE id = 4;
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'g';
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT id, name FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, coalesce(author_id::text, '-'), title FROM books ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE authors, books, ratings;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
