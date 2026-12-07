\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
CREATE ROLE by_a \; CREATE ROLE by_g;
\o
\c
\o /dev/null
CREATE DATABASE gen;
\o
\c gen :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
  CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a / b) VIRTUAL, t text GENERATED ALWAYS AS ('x' || a) VIRTUAL) \;
  INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, 30, 5), (4, 40, 8), (5, 50, 5) \;
  SELECT rowbranch.enable('gen') \; SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE gen SET b = 0 WHERE id = 1 \; INSERT INTO gen VALUES (6, 5, 0) \; DELETE FROM gen WHERE id = 4 \; UPDATE gen SET a = 51 WHERE id = 5;
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
SELECT g FROM gen WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT pk, op FROM rowbranch.diff('f') ORDER BY pk::text;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{"id": 1}';
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{"id": 6}';
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT old_row, new_row FROM rowbranch.diff('f') WHERE pk = '{"id": 4}';
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT new_row FROM rowbranch.diff('f') WHERE pk = '{"id": 5}';
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
SELECT to_jsonb(gen) FROM gen WHERE id = 5;
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT count(*) FROM rowbranch.diff('f');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.create_branch('g');
\c
SET rowbranch.branch = 'g';
SET ROLE :"boot";
UPDATE gen SET a = 11 WHERE id = 1 \; UPDATE gen SET a = 31 WHERE id = 3;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT old_row FROM rowbranch.diff('g') WHERE pk = '{"id": 1}';
\c
SET rowbranch.branch = 'g';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.merge('g');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.create_branch('h');
\c
SET rowbranch.branch = 'h';
SET ROLE :"boot";
UPDATE gen SET a = 12 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
UPDATE gen SET a = 13 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT pk, base_row, branch_row, parent_row FROM rowbranch.conflicts('h');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.merge('h');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT id, a, b FROM gen ORDER BY id;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.create_branch('k');
\c
SET rowbranch.branch = 'k';
SET ROLE :"boot";
UPDATE gen SET b = 3 WHERE id = 3;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
UPDATE gen SET b = 0 WHERE id = 3;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT base_row->'g', branch_row->'g', parent_row ? 'g' FROM rowbranch.conflicts('k');
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE casts;
\o
\c casts :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
  CREATE TABLE num (id int PRIMARY KEY, s text, n int GENERATED ALWAYS AS (s::int) VIRTUAL, w int GENERATED ALWAYS AS (length(s) * 1000000000) VIRTUAL) \;
  INSERT INTO num VALUES (1, '7'), (2, '8') \; SELECT rowbranch.enable('num') \; SELECT rowbranch.create_branch('f');
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE num SET s = 'seven' WHERE id = 1;
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
SELECT n FROM num WHERE id = 1;
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
SELECT w FROM num WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT new_row FROM rowbranch.diff('f');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.merge('f');
\c :"testdb" :"boot"
\o /dev/null
CREATE DATABASE policed;
\o
\c policed :"boot"
\o /dev/null
CREATE EXTENSION pg_rowbranch \;
  CREATE TABLE gen (id int PRIMARY KEY, a int, b int, g int GENERATED ALWAYS AS (a / b) VIRTUAL) \;
  INSERT INTO gen VALUES (1, 10, 2), (2, 20, 4), (3, -30, 5) \;
  SELECT rowbranch.enable('gen') \; SELECT rowbranch.create_branch('f') \; SELECT rowbranch.create_branch('x') \; SELECT rowbranch.create_branch('z') \;
  GRANT USAGE ON SCHEMA rowbranch TO by_a, by_g \; GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.merge(text) TO by_a, by_g \;
  GRANT SELECT, INSERT, UPDATE, DELETE ON gen TO by_a, by_g \; ALTER TABLE gen ENABLE ROW LEVEL SECURITY \;
  CREATE POLICY on_a ON gen TO by_a USING (a > 0) WITH CHECK (a > 0) \;
  CREATE POLICY on_g ON gen TO by_g USING (g > 0) WITH CHECK (g > 0);
\o
\c
SET rowbranch.branch = 'f';
SET ROLE :"boot";
UPDATE gen SET a = 22 WHERE id = 2;
\c
SET rowbranch.branch = 'x';
SET ROLE :"boot";
UPDATE gen SET a = -33 WHERE id = 3;
\c
SET rowbranch.branch = 'z';
SET ROLE :"boot";
UPDATE gen SET b = 0 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT pk, new_row->'g' FROM rowbranch.diff('f');
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT count(*) FROM rowbranch.diff('x');
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT rowbranch.merge('x');
\c
SET rowbranch.branch = 'main';
SET ROLE by_a;
SELECT rowbranch.merge('z');
\c
SET rowbranch.branch = 'main';
SET ROLE :"boot";
SELECT rowbranch.create_branch('y');
\c
SET rowbranch.branch = 'y';
SET ROLE :"boot";
UPDATE gen SET a = 11 WHERE id = 1;
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT count(*) FROM gen;
\c
SET rowbranch.branch = 'main';
SET ROLE by_g;
SELECT count(*) FROM rowbranch.diff('y');
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE gen;
DROP DATABASE casts;
DROP DATABASE policed;
DROP OWNED BY by_a, by_g;
DROP ROLE by_a, by_g;
