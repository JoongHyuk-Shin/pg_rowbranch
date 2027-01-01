\set VERBOSITY default
\set SHOW_CONTEXT never
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE SCHEMA l;
SET search_path = l;
\echo == tables, columns and a schema named like the aliases in the text of the extension
CREATE TYPE pair AS (x integer, rb_there boolean);
CREATE TABLE x (x integer, l text, k integer[] UNIQUE, pk pair, "row" text, clashing integer CHECK (clashing > 0), c boolean, "new" text GENERATED ALWAYS AS (upper("row")) STORED, PRIMARY KEY (x, l));
CREATE TABLE fk (pk integer PRIMARY KEY, x integer, l text, g text, held pair, "user" integer[], FOREIGN KEY (x, l) REFERENCES x);
CREATE TABLE asked (x pair, fk integer PRIMARY KEY, d text, k integer, l text, FOREIGN KEY (k, l) REFERENCES x ON DELETE CASCADE);
INSERT INTO x SELECT n, 'l' || n, ARRAY[n], format('(%s,t)', n)::pair, 'r' || n, n, n % 2 = 0 FROM generate_series(1, 6) n;
INSERT INTO fk SELECT n, n, 'l' || n, 'g' || n, format('(%s,f)', n)::pair, ARRAY[n] FROM generate_series(1, 2) n;
INSERT INTO asked SELECT format('(%s,)', n)::pair, n, 'd' || n, n, 'l' || n FROM generate_series(1, 4) n;
CREATE FUNCTION told() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE '% % to %', TG_TABLE_NAME, OLD, NEW; RETURN NULL; END $$;
CREATE TRIGGER x AFTER UPDATE ON x FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.*) EXECUTE FUNCTION told();
SELECT rowbranch.enable('x'), rowbranch.enable('fk'), rowbranch.enable('asked'), rowbranch.create_branch('m');
\echo == both sides write them
UPDATE x SET "row" = 'of main' WHERE x IN (1, 2);
INSERT INTO x VALUES (8, 'l8', '{8}', '(8,t)', 'r8', 8, true);
SET rowbranch.branch = 'm';
UPDATE x SET "row" = 'of m', c = NULL WHERE x.x IN (2, 3);
INSERT INTO x VALUES (1, 'l1', '{1}', NULL, 'again', 1, true) ON CONFLICT (x, l) DO UPDATE SET pk = excluded.pk, clashing = x.clashing + 1 RETURNING x, clashing, x.*::text;
WITH merged AS (MERGE INTO asked USING fk ON asked.fk = fk.pk WHEN MATCHED AND fk.x = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET d = fk.g RETURNING merge_action(), asked.fk, asked.d) SELECT * FROM merged ORDER BY fk;
DELETE FROM x WHERE x = 4;
SELECT x.*::text FROM x ORDER BY x.x FOR UPDATE;
SELECT asked.*::text FROM asked ORDER BY fk;
\echo == the lists, a decision and the merge
RESET rowbranch.branch;
SELECT tbl, pk, op, new_row FROM rowbranch.diff('m') ORDER BY tbl::text, pk::text;
SELECT tbl, pk, session_row, branch_row, columns FROM rowbranch.conflicts_from('m');
SELECT rowbranch.resolve('m', 'x', '{"x": 2, "l": "l2"}', 'mine');
SELECT pk, columns FROM rowbranch.decided_from('m');
SELECT rowbranch.merge('m');
SELECT x.*::text FROM x ORDER BY x.x;
SELECT asked.*::text FROM asked ORDER BY fk;
\echo == children that stop a decision
CREATE TABLE gone (x integer PRIMARY KEY, is_shown text);
CREATE TABLE "old" (place integer, is_told integer, shown integer REFERENCES gone, PRIMARY KEY (place, is_told));
INSERT INTO gone VALUES (1, 'made');
SELECT rowbranch.enable('gone'), rowbranch.enable('"old"');
SET rowbranch.branch = 'm';
SELECT rowbranch.merge_from('main');
DELETE FROM gone;
RESET rowbranch.branch;
UPDATE gone SET is_shown = 'of main';
INSERT INTO "old" VALUES (3, 1, 1), (2, 7, 1);
SELECT rowbranch.resolve('m', 'gone', '{"x": 1}', 'theirs');
DELETE FROM "old";
SELECT rowbranch.resolve('m', 'gone', '{"x": 1}', 'theirs');
\echo == children and a unique value that stop a merge
SET rowbranch.branch = 'm';
DELETE FROM x WHERE x = 6;
UPDATE x SET k = '{70}' WHERE x = 5;
RESET rowbranch.branch;
INSERT INTO fk VALUES (6, 6, 'l6', 'g6', '(6,t)', '{6}');
SELECT rowbranch.merge('m');
DELETE FROM fk WHERE pk = 6;
INSERT INTO x VALUES (7, 'l7', '{70}', '(7,t)', 'r7', 7, true);
SELECT rowbranch.merge('m');
SET rowbranch.branch = 'm';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('m'), rowbranch.disable('asked'), rowbranch.disable('fk'), rowbranch.disable('x'), rowbranch.disable('"old"'), rowbranch.disable('gone');
SET client_min_messages = warning;
DROP SCHEMA l CASCADE;
