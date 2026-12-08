\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_deferred;
DROP ROLE IF EXISTS rb_df_bob;
CREATE ROLE rb_df_bob LOGIN;
CREATE DATABASE rb_deferred;
\c rb_deferred :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE authors (id int PRIMARY KEY, name text) \;
CREATE TABLE books (id int PRIMARY KEY, author_id int CONSTRAINT books_author_fk REFERENCES authors (id)
  ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO authors VALUES (1, 'a1'), (2, 'a2') \;
INSERT INTO books VALUES (1, 1), (2, 2) \;
GRANT ALL ON authors, books TO rb_df_bob \;
CREATE TABLE shelves (id int PRIMARY KEY) \;
CREATE TABLE slots (id int PRIMARY KEY, shelf_id int CONSTRAINT slots_shelf_fk REFERENCES shelves DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE authors_p (id int PRIMARY KEY, name text) \;
CREATE TABLE books_p (id int PRIMARY KEY, author_id int CONSTRAINT books_p_author_fk REFERENCES authors_p (id)
  ON DELETE RESTRICT DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO authors_p VALUES (1, 'a1'), (2, 'a2') \;
INSERT INTO books_p VALUES (1, 1), (2, 2) \;
GRANT ALL ON authors_p, books_p TO rb_df_bob \;
CREATE TABLE shelves_p (id int PRIMARY KEY) \;
CREATE TABLE slots_p (id int PRIMARY KEY, shelf_id int CONSTRAINT slots_p_shelf_fk REFERENCES shelves_p DEFERRABLE INITIALLY DEFERRED);
SELECT rowbranch.enable('authors');
SELECT rowbranch.enable('books');
SELECT rowbranch.enable('shelves');
SELECT rowbranch.enable('slots');
CREATE TABLE p2 (id int PRIMARY KEY);
CREATE TABLE c2 (id int PRIMARY KEY, p int CONSTRAINT c2_p_fk REFERENCES p2 DEFERRABLE);
SELECT rowbranch.enable('p2');
SELECT rowbranch.enable('c2');
CREATE TABLE p3 (id int PRIMARY KEY);
CREATE TABLE c3 (id int PRIMARY KEY, p int CONSTRAINT c3_p_fk REFERENCES p3 DEFERRABLE INITIALLY DEFERRED);
SELECT rowbranch.enable('c3');
SELECT rowbranch.enable('p3');
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM authors WHERE id = 1;
\c
SET rowbranch.branch = 'main';
BEGIN; UPDATE authors_p SET id = 10 WHERE id = 1; SELECT 'changed'; UPDATE books_p SET author_id = 10 WHERE author_id = 1; COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books_p;
\c
SET rowbranch.branch = 'f';
BEGIN; UPDATE authors SET id = 10 WHERE id = 1; SELECT 'changed'; UPDATE books SET author_id = 10 WHERE author_id = 1; COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); DELETE FROM books_p WHERE id = 3; COMMIT; SELECT count(*) FROM books_p;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); DELETE FROM books WHERE id = 3; COMMIT; SELECT count(*) FROM books;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); UPDATE books_p SET author_id = 2 WHERE id = 3; COMMIT; DELETE FROM books_p WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); UPDATE books SET author_id = 2 WHERE id = 3; COMMIT; DELETE FROM books WHERE id = 3 RETURNING id;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9) RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; SET CONSTRAINTS ALL IMMEDIATE;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9) RETURNING id; SET CONSTRAINTS public.books_p_author_fk IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; SET CONSTRAINTS public.books_author_fk IMMEDIATE;
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS no_such_key_p IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS no_such_key IMMEDIATE;
\c
SET rowbranch.branch = 'main';
BEGIN; SAVEPOINT s; SET CONSTRAINTS books_p_author_fk IMMEDIATE; ROLLBACK TO s; INSERT INTO books_p VALUES (3, 9) RETURNING id; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; SAVEPOINT s; SET CONSTRAINTS books_author_fk IMMEDIATE; ROLLBACK TO s; INSERT INTO books VALUES (3, 9) RETURNING id; ROLLBACK;
\c rb_deferred rb_df_bob
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9) RETURNING id; COMMIT;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; COMMIT;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9) RETURNING id; SET CONSTRAINTS books_p_author_fk IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; SET CONSTRAINTS books_author_fk IMMEDIATE;
\c rb_deferred :"boot"
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; UPDATE authors_p SET id = 11 WHERE id = 10; ALTER TABLE books_p RENAME CONSTRAINT books_p_author_fk TO books_p_author_ref; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; UPDATE authors SET id = 11 WHERE id = 10; ALTER TABLE books RENAME CONSTRAINT books_author_fk TO books_author_ref; COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS books_p_author_fk IMMEDIATE; COMMIT; SELECT 'kept';
\c
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS books_author_fk IMMEDIATE; COMMIT; SELECT 'kept';
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); SAVEPOINT s; ALTER TABLE books_p RENAME CONSTRAINT books_p_author_fk TO books_p_author_ref;
   ROLLBACK TO s; SET CONSTRAINTS books_p_author_fk IMMEDIATE;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); SAVEPOINT s; ALTER TABLE books RENAME CONSTRAINT books_author_fk TO books_author_ref;
   ROLLBACK TO s; SET CONSTRAINTS books_author_fk IMMEDIATE;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); ALTER TABLE books_p RENAME CONSTRAINT books_p_author_fk TO books_p_author_ref;
   INSERT INTO books_p VALUES (4, 8); INSERT INTO authors_p VALUES (9, 'late'); SET CONSTRAINTS books_p_author_ref IMMEDIATE;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); ALTER TABLE books RENAME CONSTRAINT books_author_fk TO books_author_ref;
   INSERT INTO books VALUES (4, 8); INSERT INTO authors VALUES (9, 'late'); SET CONSTRAINTS books_author_ref IMMEDIATE;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); ALTER TABLE books_p RENAME CONSTRAINT books_p_author_fk TO books_p_author_ref;
   INSERT INTO authors_p VALUES (9, 'late'); SET CONSTRAINTS books_p_author_ref IMMEDIATE;
   ALTER TABLE books_p RENAME CONSTRAINT books_p_author_ref TO books_p_author_fk; INSERT INTO books_p VALUES (4, 7);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); ALTER TABLE books RENAME CONSTRAINT books_author_fk TO books_author_ref;
   INSERT INTO authors VALUES (9, 'late'); SET CONSTRAINTS books_author_ref IMMEDIATE;
   ALTER TABLE books RENAME CONSTRAINT books_author_ref TO books_author_fk; INSERT INTO books VALUES (4, 7);
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); ALTER TABLE books_p RENAME CONSTRAINT books_p_author_fk TO books_p_author_ref;
   ALTER TABLE books_p RENAME CONSTRAINT books_p_author_ref TO books_p_author_fk; INSERT INTO authors_p VALUES (9, 'late'); COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books_p; DELETE FROM books_p WHERE id = 3 RETURNING id;
   DELETE FROM authors_p WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); ALTER TABLE books RENAME CONSTRAINT books_author_fk TO books_author_ref;
   ALTER TABLE books RENAME CONSTRAINT books_author_ref TO books_author_fk; INSERT INTO authors VALUES (9, 'late'); COMMIT;
   SELECT string_agg(id || ':' || author_id, ' ' ORDER BY id) FROM books; DELETE FROM books WHERE id = 3 RETURNING id;
   DELETE FROM authors WHERE id = 9 RETURNING id;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk NOT DEFERRABLE;
   INSERT INTO authors_p VALUES (9, 'late'); COMMIT; DELETE FROM books_p WHERE id = 3 RETURNING id; DELETE FROM authors_p WHERE id = 9 RETURNING id;
   BEGIN; INSERT INTO slots_p VALUES (9, 99);
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk NOT DEFERRABLE;
   INSERT INTO authors VALUES (9, 'late'); COMMIT; DELETE FROM books WHERE id = 3 RETURNING id; DELETE FROM authors WHERE id = 9 RETURNING id;
   BEGIN; INSERT INTO slots VALUES (9, 99);
\c
SET rowbranch.branch = 'main';
ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY DEFERRED;
   BEGIN; INSERT INTO slots_p VALUES (1, 5); INSERT INTO shelves_p VALUES (5); COMMIT; SELECT count(*) FROM slots_p;
\c
SET rowbranch.branch = 'f';
ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY DEFERRED;
   BEGIN; INSERT INTO slots VALUES (1, 5); INSERT INTO shelves VALUES (5); COMMIT; SELECT count(*) FROM slots;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO slots_p VALUES (2, 6) RETURNING id; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO slots VALUES (2, 6) RETURNING id; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM shelves_p WHERE id = 5; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   SELECT 'altered'; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM shelves WHERE id = 5; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   SELECT 'altered'; COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM shelves_p WHERE id = 5; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   DO $$ BEGIN INSERT INTO slots_p VALUES (2, 6); EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'refused at once'; END $$;
   DELETE FROM slots_p WHERE id = 1; COMMIT; SELECT (SELECT count(*) FROM shelves_p), (SELECT count(*) FROM slots_p);
   BEGIN; INSERT INTO slots_p VALUES (2, 6);
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM shelves WHERE id = 5; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   DO $$ BEGIN INSERT INTO slots VALUES (2, 6); EXCEPTION WHEN foreign_key_violation THEN RAISE NOTICE 'refused at once'; END $$;
   DELETE FROM slots WHERE id = 1; COMMIT; SELECT (SELECT count(*) FROM shelves), (SELECT count(*) FROM slots);
   BEGIN; INSERT INTO slots VALUES (2, 6);
\c
SET rowbranch.branch = 'main';
INSERT INTO shelves_p VALUES (5); INSERT INTO slots_p VALUES (1, 5);
   BEGIN; SET CONSTRAINTS slots_p_shelf_fk DEFERRED; DELETE FROM shelves_p WHERE id = 5;
   ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY DEFERRED; INSERT INTO shelves_p VALUES (5); COMMIT;
   BEGIN; INSERT INTO slots_p VALUES (2, 6); SELECT 'deferred'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
INSERT INTO shelves VALUES (5); INSERT INTO slots VALUES (1, 5);
   BEGIN; SET CONSTRAINTS slots_shelf_fk DEFERRED; DELETE FROM shelves WHERE id = 5;
   ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY DEFERRED; INSERT INTO shelves VALUES (5); COMMIT;
   BEGIN; INSERT INTO slots VALUES (2, 6); SELECT 'deferred'; ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS slots_p_shelf_fk DEFERRED; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   INSERT INTO slots_p VALUES (2, 6); SELECT 'deferred'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS slots_shelf_fk DEFERRED; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
   INSERT INTO slots VALUES (2, 6); SELECT 'deferred'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM shelves WHERE id = 5; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk NOT DEFERRABLE;
\c
SET rowbranch.branch = 'main';
BEGIN; SAVEPOINT s; INSERT INTO slots_p VALUES (2, 6); ROLLBACK TO s;
   ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;
   BEGIN; INSERT INTO slots_p VALUES (2, 6);
\c
SET rowbranch.branch = 'f';
BEGIN; SAVEPOINT s; INSERT INTO slots VALUES (2, 6); ROLLBACK TO s;
   ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;
   BEGIN; INSERT INTO slots VALUES (2, 6);
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS slots_p_shelf_fk DEFERRED; INSERT INTO slots_p VALUES (2, 6); INSERT INTO shelves_p VALUES (6);
   SET CONSTRAINTS slots_p_shelf_fk IMMEDIATE; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY DEFERRED; COMMIT;
   SELECT count(*) FROM slots_p;
\c
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS slots_shelf_fk DEFERRED; INSERT INTO slots VALUES (2, 6); INSERT INTO shelves VALUES (6);
   SET CONSTRAINTS slots_shelf_fk IMMEDIATE; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY DEFERRED; COMMIT;
   SELECT count(*) FROM slots;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO slots_p VALUES (3, 7); SAVEPOINT s; INSERT INTO shelves_p VALUES (7); SET CONSTRAINTS slots_p_shelf_fk IMMEDIATE;
   ROLLBACK TO s; ALTER TABLE slots_p ALTER CONSTRAINT slots_p_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO slots VALUES (3, 7); SAVEPOINT s; INSERT INTO shelves VALUES (7); SET CONSTRAINTS slots_shelf_fk IMMEDIATE;
   ROLLBACK TO s; ALTER TABLE slots ALTER CONSTRAINT slots_shelf_fk DEFERRABLE INITIALLY IMMEDIATE;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9); ALTER TABLE slots_p DROP CONSTRAINT slots_p_shelf_fk; SELECT 'dropped'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9); ALTER TABLE slots DROP CONSTRAINT slots_shelf_fk; SELECT 'dropped'; ROLLBACK;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM shelves_p WHERE id = 5; ALTER TABLE slots_p DROP CONSTRAINT slots_p_shelf_fk;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM shelves WHERE id = 5; ALTER TABLE slots DROP CONSTRAINT slots_shelf_fk;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO books_p VALUES (3, 9) RETURNING id; ALTER TABLE books_p DROP CONSTRAINT books_p_author_fk;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO books VALUES (3, 9) RETURNING id; ALTER TABLE books DROP CONSTRAINT books_author_fk;
\c
SET rowbranch.branch = 'main';
ALTER TABLE books_p DROP CONSTRAINT books_p_author_fk; BEGIN; SET CONSTRAINTS books_p_author_fk IMMEDIATE;
\c
SET rowbranch.branch = 'f';
ALTER TABLE books DROP CONSTRAINT books_author_fk; BEGIN; SET CONSTRAINTS books_author_fk IMMEDIATE;
\c
SELECT string_agg(conname, ' ' ORDER BY conname) FROM pg_constraint WHERE contype = 't';
SELECT count(*) FROM pg_trigger WHERE tgrelid = 'rowbranch.deferred_checks'::regclass;
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS c2_p_fk IMMEDIATE; COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
DROP TABLE p2 CASCADE;
\o
\c
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS c2_p_fk IMMEDIATE;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO c3 VALUES (1, 1); INSERT INTO p3 VALUES (1); COMMIT; SELECT count(*) FROM c3;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO c3 VALUES (2, 2) RETURNING id; COMMIT;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.drop_branch('f');
CREATE TABLE teams (id int PRIMARY KEY, rank int, CONSTRAINT teams_rank_key UNIQUE (rank) DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE players (id int PRIMARY KEY, team_id int CONSTRAINT players_team_fk REFERENCES teams DEFERRABLE INITIALLY DEFERRED,
  note text) \;
CREATE TABLE shifts (id int PRIMARY KEY, during int4range,
  CONSTRAINT shifts_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED) \;
CREATE SCHEMA depot \;
CREATE TABLE depot.codes (id int PRIMARY KEY, n int CONSTRAINT codes_n_key UNIQUE DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO teams VALUES (1, 1), (2, 2) \;
INSERT INTO players VALUES (10, 1), (20, 2) \;
INSERT INTO shifts VALUES (1, '[1,5)') \;
INSERT INTO depot.codes VALUES (1, 1), (2, 2) \;
GRANT ALL ON teams, players, shifts TO rb_df_bob;
CREATE TABLE teams_p (id int PRIMARY KEY, rank int, CONSTRAINT teams_p_rank_key UNIQUE (rank) DEFERRABLE INITIALLY DEFERRED) \;
CREATE TABLE players_p (id int PRIMARY KEY, team_id int CONSTRAINT players_p_team_fk REFERENCES teams_p DEFERRABLE INITIALLY DEFERRED,
  note text) \;
CREATE TABLE shifts_p (id int PRIMARY KEY, during int4range,
  CONSTRAINT shifts_p_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED) \;
CREATE SCHEMA depot_p \;
CREATE TABLE depot_p.codes (id int PRIMARY KEY, n int CONSTRAINT codes_n_key UNIQUE DEFERRABLE INITIALLY DEFERRED) \;
INSERT INTO teams_p VALUES (1, 1), (2, 2) \;
INSERT INTO players_p VALUES (10, 1), (20, 2) \;
INSERT INTO shifts_p VALUES (1, '[1,5)') \;
INSERT INTO depot_p.codes VALUES (1, 1), (2, 2) \;
GRANT ALL ON teams_p, players_p, shifts_p TO rb_df_bob;
SELECT rowbranch.enable('teams');
SELECT rowbranch.enable('players');
SELECT rowbranch.enable('shifts');
SELECT rowbranch.enable('depot.codes');
SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled WHERE user_rel::text IN ('teams', 'players', 'shifts', 'depot.codes');
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); ALTER TABLE players_p ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); ALTER TABLE players ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE teams_p DROP COLUMN rank, ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE teams DROP COLUMN rank, ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; UPDATE teams_p SET rank = 2 WHERE id = 1; ALTER TABLE teams_p OWNER TO rb_df_bob;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; UPDATE teams SET rank = 2 WHERE id = 1; ALTER TABLE teams OWNER TO rb_df_bob;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shifts_p VALUES (2, '[2,3)'); ALTER TABLE shifts_p ENABLE ROW LEVEL SECURITY;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shifts VALUES (2, '[2,3)'); ALTER TABLE shifts ENABLE ROW LEVEL SECURITY;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); ALTER TABLE teams_p ADD COLUMN e int; ALTER TABLE shifts_p ADD COLUMN e int; SELECT 'altered'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); ALTER TABLE teams ADD COLUMN e int; ALTER TABLE shifts ADD COLUMN e int; SELECT 'altered'; ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shifts_p VALUES (2, '[2,3)'); INSERT INTO players_p VALUES (30, 99); INSERT INTO teams_p VALUES (99, 99); SET CONSTRAINTS players_p_team_fk IMMEDIATE;
   ALTER TABLE players_p ADD COLUMN e int; SELECT 'altered'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shifts VALUES (2, '[2,3)'); INSERT INTO players VALUES (30, 99); INSERT INTO teams VALUES (99, 99); SET CONSTRAINTS players_team_fk IMMEDIATE;
   ALTER TABLE players ADD COLUMN e int; SELECT 'altered'; ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO depot_p.codes VALUES (3, 3); UPDATE depot_p.codes SET n = n + 10; ALTER TABLE depot_p.codes ADD COLUMN e int;
   TRUNCATE depot_p.codes; DROP TABLE depot_p.codes; SELECT 'dropped'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO depot.codes VALUES (3, 3); UPDATE depot.codes SET n = n + 10; ALTER TABLE depot.codes ADD COLUMN e int;
   TRUNCATE depot.codes; DROP TABLE depot.codes; SELECT 'dropped'; ROLLBACK;
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN;
UPDATE depot.codes SET n = 77 WHERE id = 1;
ROLLBACK;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS ALL IMMEDIATE; UPDATE depot.codes SET n = 77 WHERE id = 2; ALTER TABLE depot.codes ADD COLUMN e int; SELECT 'altered'; ROLLBACK;
\o
\c rb_deferred rb_df_bob
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); ALTER TABLE players_p ADD COLUMN e int;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); ALTER TABLE players ADD COLUMN e int;
\c rb_deferred :"boot"
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); SET TRANSACTION READ ONLY; ALTER TABLE players_p ADD COLUMN e int;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); SET TRANSACTION READ ONLY; ALTER TABLE players ADD COLUMN e int;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; CREATE INDEX IF NOT EXISTS teams_p_rank_key ON teams_p (id);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; CREATE INDEX IF NOT EXISTS teams_rank_key ON teams (id);
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); CREATE INDEX ON players_p ((nosuch + 1));
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); CREATE INDEX ON players ((nosuch + 1));
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); CREATE INDEX ON teams_p (id); SELECT 'made'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); CREATE INDEX ON teams (id); SELECT 'made'; ROLLBACK;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
BEGIN; INSERT INTO players_p VALUES (30, 99); DO $$ BEGIN FOR i IN 1..2 LOOP BEGIN CREATE INDEX players_p_e ON players_p ((team_id + 1));
   EXCEPTION WHEN object_in_use THEN RAISE NOTICE '%', SQLERRM; DELETE FROM players_p WHERE id = 29 + i; SET CONSTRAINTS ALL IMMEDIATE; END;
   END LOOP; END $$; COMMIT; DROP INDEX players_p_e; SELECT count(*) FROM players_p;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
\set VERBOSITY default
BEGIN; INSERT INTO players VALUES (30, 99); DO $$ BEGIN FOR i IN 1..2 LOOP BEGIN CREATE INDEX players_e ON players ((team_id + 1));
   EXCEPTION WHEN object_in_use THEN RAISE NOTICE '%', SQLERRM; DELETE FROM players WHERE id = 29 + i; SET CONSTRAINTS ALL IMMEDIATE; END;
   END LOOP; END $$; COMMIT; DROP INDEX players_e; SELECT count(*) FROM players;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; UPDATE teams_p SET rank = 2 WHERE id = 1; TRUNCATE teams_p, players_p;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; UPDATE teams SET rank = 2 WHERE id = 1; TRUNCATE teams, players;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); TRUNCATE nosuch, players_p;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); TRUNCATE nosuch, players;
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO players_p VALUES (30, 99); SET TRANSACTION READ ONLY; TRUNCATE players_p;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO players VALUES (30, 99); SET TRANSACTION READ ONLY; TRUNCATE players;
\c
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; TRUNCATE players_p; SELECT count(*) FROM players_p; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; TRUNCATE players; SELECT count(*) FROM players; ROLLBACK;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shifts_p VALUES (2, '[2,3)'); DROP TABLE shifts_p;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shifts VALUES (2, '[2,3)'); DROP TABLE shifts;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; INSERT INTO shifts_p VALUES (2, '[2,3)'); DROP TABLE shifts_p, nosuch;
\c
SET rowbranch.branch = 'f';
BEGIN; INSERT INTO shifts VALUES (2, '[2,3)'); DROP TABLE shifts, nosuch;
\c
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; DROP TABLE players_p; SELECT 'dropped'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; DROP TABLE players; SELECT 'dropped'; ROLLBACK;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY default
BEGIN; INSERT INTO players_p VALUES (30, 99); DROP TABLE teams_p CASCADE; SELECT 'dropped'; ROLLBACK;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
\set VERBOSITY default
BEGIN; INSERT INTO players VALUES (30, 99); DROP TABLE teams CASCADE; SELECT 'dropped'; ROLLBACK;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; UPDATE depot_p.codes SET n = 1; DROP SCHEMA depot_p CASCADE;
\c
SET rowbranch.branch = 'f';
BEGIN; UPDATE depot.codes SET n = 1; DROP SCHEMA depot CASCADE;
\c
SET rowbranch.branch = 'main';
SELECT (SELECT count(*) FROM teams_p), (SELECT count(*) FROM players_p), (SELECT count(*) FROM shifts_p), (SELECT count(*) FROM depot_p.codes);
   DROP SCHEMA depot_p CASCADE; SELECT 'dropped';
\c
SET rowbranch.branch = 'f';
SELECT (SELECT count(*) FROM teams), (SELECT count(*) FROM players), (SELECT count(*) FROM shifts), (SELECT count(*) FROM depot.codes);
   DROP SCHEMA depot CASCADE; SELECT 'dropped';
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE players_p ALTER COLUMN note TYPE varchar(40); COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE players_p DROP COLUMN note; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE players DROP COLUMN note; COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE players_p ALTER COLUMN team_id TYPE bigint;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN team_id TYPE bigint;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; SAVEPOINT s; ALTER TABLE players_p ALTER COLUMN note TYPE varchar(40); ROLLBACK TO s; ALTER TABLE players_p DROP COLUMN note; COMMIT;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; SAVEPOINT s; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); ROLLBACK TO s; ALTER TABLE players DROP COLUMN note; COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE players_p ALTER COLUMN note TYPE varchar(40); DELETE FROM players_p WHERE id = 20; SET CONSTRAINTS ALL IMMEDIATE; SELECT 'passed'; ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); DELETE FROM players WHERE id = 20; SET CONSTRAINTS ALL IMMEDIATE; SELECT 'passed'; ROLLBACK;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; SET CONSTRAINTS players_p_team_fk IMMEDIATE; ALTER TABLE players_p ALTER COLUMN note TYPE varchar(40); INSERT INTO players_p VALUES (30, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; SET CONSTRAINTS players_team_fk IMMEDIATE; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); INSERT INTO players VALUES (30, 99);
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN; DELETE FROM teams_p WHERE id = 2; ALTER TABLE players_p ALTER COLUMN note TYPE varchar(40); ALTER TABLE teams_p ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN; DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); ALTER TABLE teams ADD COLUMN e int;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
BEGIN; COMMENT ON CONSTRAINT players_team_fk ON players IS 'of players';
     CREATE FUNCTION same_name() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN
       IF EXISTS (SELECT 1 FROM pg_class WHERE relname LIKE 'rowbranch_old_%')
          AND (SELECT count(*) FROM pg_constraint WHERE contype = 't' AND conname = 'players_team_fk') = 1 THEN
         ALTER TABLE public.shifts ADD CONSTRAINT players_team_fk FOREIGN KEY (id) REFERENCES public.teams DEFERRABLE INITIALLY DEFERRED;
         ALTER TABLE public.shifts ADD COLUMN e int;
         ALTER TABLE public.shifts DROP COLUMN e;
       END IF; END $$;
     CREATE EVENT TRIGGER same_name ON ddl_command_end WHEN TAG IN ('CREATE VIEW') EXECUTE FUNCTION same_name();
     DELETE FROM teams WHERE id = 2; ALTER TABLE players ALTER COLUMN note TYPE varchar(40); DROP EVENT TRIGGER same_name;
     SELECT string_agg(conrelid::regclass || ' ' || coalesce(obj_description(oid, 'pg_constraint'), '-'), ', ' ORDER BY conrelid::regclass::text)
       FROM pg_constraint WHERE contype = 't' AND conname = 'players_team_fk';
     COMMIT;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_deferred;
DROP OWNED BY rb_df_bob;
DROP ROLE rb_df_bob;
