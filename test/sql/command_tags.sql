\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE notes (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO notes (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
CREATE TABLE notes_on_main (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO notes_on_main (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
CREATE TABLE notes_on_f (id int PRIMARY KEY, val text NOT NULL);
INSERT INTO notes_on_f (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
CREATE TABLE sized (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
INSERT INTO sized (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
CREATE TABLE sized_on_main (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
INSERT INTO sized_on_main (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
CREATE TABLE sized_on_f (id int PRIMARY KEY, val text NOT NULL, len int GENERATED ALWAYS AS (length(val)) STORED);
INSERT INTO sized_on_f (id, val) SELECT k, 'v' || k FROM generate_series(1, 5) k;
SELECT rowbranch.enable('notes');
SELECT rowbranch.enable('sized');
SELECT rowbranch.create_branch('f');
\o
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
PREPARE change AS UPDATE notes_on_main SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
PREPARE change AS UPDATE notes SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes_on_main SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE notes SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes_on_main WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes_on_main WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes_on_main WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes_on_main (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes_on_main (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes_on_main (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes_on_main (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO notes (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes_on_main t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
BEGIN;
UPDATE notes_on_main SET val = 'tx' WHERE id = 1;
DELETE FROM notes_on_main WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
BEGIN;
UPDATE notes SET val = 'tx' WHERE id = 1;
DELETE FROM notes WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes_on_main;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM notes;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
SELECT count(*) FROM notes_on_main;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
SELECT count(*) FROM notes;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
PREPARE change AS UPDATE notes_on_f SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
PREPARE change AS UPDATE notes SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes_on_f SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE notes SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes_on_f WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes_on_f WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes_on_f WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes_on_f (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes_on_f (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes_on_f (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes_on_f (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO notes (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes_on_f t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
BEGIN;
UPDATE notes_on_f SET val = 'tx' WHERE id = 1;
DELETE FROM notes_on_f WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
BEGIN;
UPDATE notes SET val = 'tx' WHERE id = 1;
DELETE FROM notes WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes_on_f;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM notes;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
SELECT count(*) FROM notes_on_f;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
SELECT count(*) FROM notes;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
PREPARE change AS UPDATE sized_on_main SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
PREPARE change AS UPDATE sized SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized_on_main SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
UPDATE sized SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized_on_main WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized_on_main WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized_on_main WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized_on_main (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized_on_main (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized_on_main (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized_on_main (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
INSERT INTO sized (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized_on_main t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
BEGIN;
UPDATE sized_on_main SET val = 'tx' WHERE id = 1;
DELETE FROM sized_on_main WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
BEGIN;
UPDATE sized SET val = 'tx' WHERE id = 1;
DELETE FROM sized WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized_on_main;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
DELETE FROM sized;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
SELECT count(*) FROM sized_on_main;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'main';
SELECT count(*) FROM sized;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'u1' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'u1b' WHERE id = 1;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'none' WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = val || '!';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = 'r' WHERE id = 2 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized t SET val = 'from' FROM (VALUES (2), (3)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
PREPARE change AS UPDATE sized_on_f SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
PREPARE change AS UPDATE sized SET val = $1 WHERE id = $2;
EXECUTE change('p', 1);
EXECUTE change('p', 98);
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized_on_f SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
UPDATE sized SET val = $1 WHERE id = $2 \bind 'bound' 2 \g
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized_on_f WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized WHERE id = 4;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized_on_f WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized WHERE id = 99;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized_on_f WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized WHERE id = 3 RETURNING id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized_on_f (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized (id, val) VALUES (10, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized_on_f (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized (id, val) VALUES (11, 'i'), (12, 'i');
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized_on_f (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized (id, val) VALUES (10, 'i') ON CONFLICT (id) DO UPDATE SET val = 'up';
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized_on_f (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
INSERT INTO sized (id, val) VALUES (10, 'i') ON CONFLICT (id) DO NOTHING;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized_on_f t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized t USING (VALUES (11)) s(id) WHERE t.id = s.id;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
BEGIN;
UPDATE sized_on_f SET val = 'tx' WHERE id = 1;
DELETE FROM sized_on_f WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
BEGIN;
UPDATE sized SET val = 'tx' WHERE id = 1;
DELETE FROM sized WHERE id = 12;
COMMIT;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized_on_f;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
DELETE FROM sized;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
SELECT count(*) FROM sized_on_f;
\set QUIET on
\c
\set QUIET off
SET rowbranch.branch = 'f';
SELECT count(*) FROM sized;
\set QUIET on
\c
SET client_min_messages = warning;
DROP TABLE notes_on_main, notes_on_f, sized_on_main, sized_on_f, notes, sized;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
