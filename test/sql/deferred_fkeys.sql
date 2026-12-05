\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text);
CREATE TABLE books (id int PRIMARY KEY, author_id int CONSTRAINT books_author_fk REFERENCES authors (id) DEFERRABLE INITIALLY DEFERRED, title text);
CREATE TABLE notes (id int PRIMARY KEY, book_id int CONSTRAINT notes_book_fk REFERENCES books (id) DEFERRABLE INITIALLY IMMEDIATE);
INSERT INTO authors VALUES (1, 'a1'), (2, 'a2');
INSERT INTO books VALUES (1, 1, 'b1'), (2, 2, 'b2');
INSERT INTO notes VALUES (1, 1);
CREATE TABLE authors_on_main (id int PRIMARY KEY, name text);
CREATE TABLE books_on_main (id int PRIMARY KEY, author_id int CONSTRAINT books_on_main_author_fk REFERENCES authors_on_main (id) DEFERRABLE INITIALLY DEFERRED, title text);
CREATE TABLE notes_on_main (id int PRIMARY KEY, book_id int CONSTRAINT notes_on_main_book_fk REFERENCES books_on_main (id) DEFERRABLE INITIALLY IMMEDIATE);
INSERT INTO authors_on_main VALUES (1, 'a1'), (2, 'a2');
INSERT INTO books_on_main VALUES (1, 1, 'b1'), (2, 2, 'b2');
INSERT INTO notes_on_main VALUES (1, 1);
CREATE TABLE authors_on_f (id int PRIMARY KEY, name text);
CREATE TABLE books_on_f (id int PRIMARY KEY, author_id int CONSTRAINT books_on_f_author_fk REFERENCES authors_on_f (id) DEFERRABLE INITIALLY DEFERRED, title text);
CREATE TABLE notes_on_f (id int PRIMARY KEY, book_id int CONSTRAINT notes_on_f_book_fk REFERENCES books_on_f (id) DEFERRABLE INITIALLY IMMEDIATE);
INSERT INTO authors_on_f VALUES (1, 'a1'), (2, 'a2');
INSERT INTO books_on_f VALUES (1, 1, 'b1'), (2, 2, 'b2');
INSERT INTO notes_on_f VALUES (1, 1);
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('authors');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('books');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('notes');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
DELETE FROM books_on_main WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
DELETE FROM books WHERE id = 2 RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_main VALUES (10, 5, 'early');
INSERT INTO authors_on_main VALUES (5, 'late');
COMMIT;
SELECT count(*) FROM books_on_main WHERE author_id = 5;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books VALUES (10, 5, 'early');
INSERT INTO authors VALUES (5, 'late');
COMMIT;
SELECT count(*) FROM books WHERE author_id = 5;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_main VALUES (11, 6, 'orphan unless its author is there') RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books VALUES (11, 6, 'orphan unless its author is there') RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT count(*) FROM books_on_main WHERE id = 11;
\c
SET client_min_messages = warning;
SELECT count(*) FROM books WHERE id = 11;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO books_on_main VALUES (12, 7, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO books VALUES (12, 7, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_main VALUES (13, 7, 'pending') RETURNING id;
SET CONSTRAINTS books_on_main_author_fk IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books VALUES (13, 7, 'pending') RETURNING id;
SET CONSTRAINTS books_author_fk IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors_on_main WHERE id = 5;
DELETE FROM books_on_main WHERE author_id = 5;
COMMIT;
SELECT count(*) FROM authors_on_main WHERE id = 5;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors WHERE id = 5;
DELETE FROM books WHERE author_id = 5;
COMMIT;
SELECT count(*) FROM authors WHERE id = 5;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors_on_main WHERE id = 2 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors WHERE id = 2 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT count(*) FROM authors_on_main WHERE id = 2;
\c
SET client_min_messages = warning;
SELECT count(*) FROM authors WHERE id = 2;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors_on_main SET id = 100 WHERE id = 1;
UPDATE books_on_main SET author_id = 100 WHERE author_id = 1;
COMMIT;
SELECT id, author_id FROM books_on_main ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors SET id = 100 WHERE id = 1;
UPDATE books SET author_id = 100 WHERE author_id = 1;
COMMIT;
SELECT id, author_id FROM books ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors_on_main SET id = 101 WHERE id = 100 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors SET id = 101 WHERE id = 100 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO books_on_main VALUES (14, 8, 'gone');
ROLLBACK TO s;
INSERT INTO books_on_main VALUES (15, 100, 'kept');
COMMIT;
SELECT id FROM books_on_main WHERE id IN (14, 15);
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO books VALUES (14, 8, 'gone');
ROLLBACK TO s;
INSERT INTO books VALUES (15, 100, 'kept');
COMMIT;
SELECT id FROM books WHERE id IN (14, 15);
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO notes_on_main VALUES (20, 99) RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO notes VALUES (20, 99) RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS notes_on_main_book_fk DEFERRED;
INSERT INTO notes_on_main VALUES (21, 30);
INSERT INTO books_on_main VALUES (30, 100, 'for the note');
COMMIT;
SELECT id, book_id FROM notes_on_main ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS notes_book_fk DEFERRED;
INSERT INTO notes VALUES (21, 30);
INSERT INTO books VALUES (30, 100, 'for the note');
COMMIT;
SELECT id, book_id FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO notes_on_main VALUES (22, 31) RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO notes VALUES (22, 31) RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM authors_on_main), (SELECT count(*) FROM books_on_main), (SELECT count(*) FROM notes_on_main);
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM authors), (SELECT count(*) FROM books), (SELECT count(*) FROM notes);
\c
SET client_min_messages = warning;
INSERT INTO authors_on_f VALUES (6, 'only on f') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO authors VALUES (6, 'only on f') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_f VALUES (10, 5, 'early');
INSERT INTO authors_on_f VALUES (5, 'late');
COMMIT;
SELECT count(*) FROM books_on_f WHERE author_id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO books VALUES (10, 5, 'early');
INSERT INTO authors VALUES (5, 'late');
COMMIT;
SELECT count(*) FROM books WHERE author_id = 5;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_f VALUES (11, 6, 'orphan unless its author is there') RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO books VALUES (11, 6, 'orphan unless its author is there') RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT count(*) FROM books_on_f WHERE id = 11;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM books WHERE id = 11;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO books_on_f VALUES (12, 7, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SET CONSTRAINTS ALL IMMEDIATE;
INSERT INTO books VALUES (12, 7, 'orphan') RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO books_on_f VALUES (13, 7, 'pending') RETURNING id;
SET CONSTRAINTS books_on_f_author_fk IMMEDIATE;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO books VALUES (13, 7, 'pending') RETURNING id;
SET CONSTRAINTS books_author_fk IMMEDIATE;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors_on_f WHERE id = 5;
DELETE FROM books_on_f WHERE author_id = 5;
COMMIT;
SELECT count(*) FROM authors_on_f WHERE id = 5;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM authors WHERE id = 5;
DELETE FROM books WHERE author_id = 5;
COMMIT;
SELECT count(*) FROM authors WHERE id = 5;
\c
SET client_min_messages = warning;
BEGIN;
DELETE FROM authors_on_f WHERE id = 2 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM authors WHERE id = 2 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT count(*) FROM authors_on_f WHERE id = 2;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT count(*) FROM authors WHERE id = 2;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors_on_f SET id = 100 WHERE id = 1;
UPDATE books_on_f SET author_id = 100 WHERE author_id = 1;
COMMIT;
SELECT id, author_id FROM books_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
UPDATE authors SET id = 100 WHERE id = 1;
UPDATE books SET author_id = 100 WHERE author_id = 1;
COMMIT;
SELECT id, author_id FROM books ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
UPDATE authors_on_f SET id = 101 WHERE id = 100 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
UPDATE authors SET id = 101 WHERE id = 100 RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
BEGIN;
SAVEPOINT s;
INSERT INTO books_on_f VALUES (14, 8, 'gone');
ROLLBACK TO s;
INSERT INTO books_on_f VALUES (15, 100, 'kept');
COMMIT;
SELECT id FROM books_on_f WHERE id IN (14, 15);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SAVEPOINT s;
INSERT INTO books VALUES (14, 8, 'gone');
ROLLBACK TO s;
INSERT INTO books VALUES (15, 100, 'kept');
COMMIT;
SELECT id FROM books WHERE id IN (14, 15);
\c
SET client_min_messages = warning;
BEGIN;
INSERT INTO notes_on_f VALUES (20, 99) RETURNING id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO notes VALUES (20, 99) RETURNING id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS notes_on_f_book_fk DEFERRED;
INSERT INTO notes_on_f VALUES (21, 30);
INSERT INTO books_on_f VALUES (30, 100, 'for the note');
COMMIT;
SELECT id, book_id FROM notes_on_f ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SET CONSTRAINTS notes_book_fk DEFERRED;
INSERT INTO notes VALUES (21, 30);
INSERT INTO books VALUES (30, 100, 'for the note');
COMMIT;
SELECT id, book_id FROM notes ORDER BY id;
\c
SET client_min_messages = warning;
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO notes_on_f VALUES (22, 31) RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
BEGIN;
SET CONSTRAINTS ALL DEFERRED;
INSERT INTO notes VALUES (22, 31) RETURNING id;
COMMIT;
\c
SET client_min_messages = warning;
SELECT (SELECT count(*) FROM authors_on_f), (SELECT count(*) FROM books_on_f), (SELECT count(*) FROM notes_on_f);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM authors), (SELECT count(*) FROM books), (SELECT count(*) FROM notes);
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('g');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'g';
BEGIN;
INSERT INTO books VALUES (40, 200, 'g');
INSERT INTO authors VALUES (200, 'g');
COMMIT;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('g');
\c
SET client_min_messages = warning;
SELECT b.id, a.name FROM books b JOIN authors a ON a.id = b.author_id WHERE b.id = 40;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('k');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'k';
BEGIN;
DELETE FROM authors WHERE id = 200;
DELETE FROM books WHERE id = 40;
COMMIT;
\o
\c
SET client_min_messages = warning;
\o /dev/null
INSERT INTO books VALUES (42, 200, 'main');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.merge('k');
\o
\c
SET client_min_messages = warning;
SELECT id FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
\o /dev/null
DELETE FROM books WHERE id = 42;
\o
\c
SET client_min_messages = warning;
SELECT rowbranch.merge('k');
\c
SET client_min_messages = warning;
SELECT id FROM authors ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id FROM books ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE authors_on_main, books_on_main, notes_on_main, authors_on_f, books_on_f, notes_on_f, authors, books, notes;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
