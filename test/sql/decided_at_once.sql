\set VERBOSITY terse
\pset format unaligned
\pset tuples_only on
CREATE SCHEMA orchard;
SET search_path = orchard;
CREATE TABLE tree (id integer PRIMARY KEY, number integer UNIQUE, note text);
CREATE TABLE branch (id integer PRIMARY KEY, tree integer REFERENCES tree ON DELETE CASCADE, note text);
CREATE TABLE apple (id integer PRIMARY KEY, branch integer REFERENCES branch ON DELETE SET NULL, note text);
CREATE TABLE ladder (id integer PRIMARY KEY, note text);
INSERT INTO tree SELECT n, n, 'made' FROM generate_series(1, 5) AS n;
INSERT INTO branch SELECT n, n, 'made' FROM generate_series(1, 5) AS n;
INSERT INTO apple SELECT n, n, 'made' FROM generate_series(1, 5) AS n;
INSERT INTO ladder VALUES (1, 'made'), (2, 'made');
SELECT count(rowbranch.enable(name)) FROM unnest('{tree,branch,apple,ladder}'::regclass[]) AS name;
SELECT rowbranch.create_branch('b');
CREATE FUNCTION rows_here() RETURNS text LANGUAGE sql AS $$
    SELECT concat_ws('; ', 'trees ' || (SELECT string_agg(format('%s no %s %s', id, number, note), ', ' ORDER BY id) FROM tree), 'branches ' || (SELECT string_agg(format('%s of %s %s', id, tree, note), ', ' ORDER BY id) FROM branch),
                     'apples ' || (SELECT string_agg(format('%s of %s %s', id, coalesce(branch::text, '-'), note), ', ' ORDER BY id) FROM apple), 'ladders ' || (SELECT string_agg(format('%s %s', id, note), ', ' ORDER BY id) FROM ladder))
$$;
CREATE FUNCTION rows_after(giver text, VARIADIC calls text[]) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
    call text;
    answer text;
    merged text := CASE giver WHEN 'main' THEN 'merge_from' ELSE 'merge' END;
BEGIN
    BEGIN
        FOREACH call IN ARRAY calls || format('SELECT %s FROM rowbranch.conflicts_from(%L)', '''in conflict '' || count(*)', giver) || format('SELECT ''merged '' || (rowbranch.%s(%L) >= 0)', merged, giver) LOOP
            BEGIN
                EXECUTE replace(call, 'THERE', quote_literal(giver)) INTO answer;
            EXCEPTION WHEN OTHERS THEN
                answer := SQLSTATE || ' ' || SQLERRM;
            END;
            RETURN NEXT answer;
        END LOOP;
        RETURN NEXT rows_here();
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
END
$$;
\echo == rows that both changed, one that each deleted, with the rows that reference them
UPDATE tree SET note = 'main' WHERE id IN (1, 2);
UPDATE tree SET number = 33 WHERE id = 3;
DELETE FROM tree WHERE id = 4;
UPDATE branch SET note = 'main' WHERE id = 1;
UPDATE ladder SET note = 'main';
SET rowbranch.branch = 'b';
UPDATE tree SET note = 'b' WHERE id IN (1, 4);
UPDATE tree SET number = 303 WHERE id = 3;
DELETE FROM tree WHERE id = 2;
UPDATE branch SET note = 'b' WHERE id = 1;
UPDATE ladder SET note = 'b' WHERE id = 1;
RESET rowbranch.branch;
SELECT tbl, pk FROM rowbranch.conflicts_from('b') ORDER BY tbl::text, pk;
SELECT rows_here();
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''mine'')', 'SELECT rowbranch.resolve(THERE, ''theirs'')');
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''theirs'')', 'SELECT rowbranch.resolve(THERE, ''mine'')');
\echo a row decided before stays as it was decided
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''ladder'', ''{"id": 1}'', ''mine'')', 'SELECT rowbranch.resolve(THERE, ''theirs'')');
SET rowbranch.branch = 'b';
SELECT rows_here();
SELECT rows_after('main', 'SELECT rowbranch.resolve(THERE, ''mine'')');
SELECT rows_after('main', 'SELECT rowbranch.resolve(THERE, ''theirs'')');
RESET rowbranch.branch;
\echo == all of them or none
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''undecided'')', 'SELECT rowbranch.resolve(THERE, NULL)');
SELECT rows_after('b', 'INSERT INTO branch VALUES (12, 2, ''main'') RETURNING id', 'SELECT rowbranch.resolve(THERE, ''theirs'')', 'SELECT rowbranch.resolve(THERE, ''mine'')');
\echo == the rights and the policies of the role
CREATE ROLE regress_rb_picker;
GRANT USAGE ON SCHEMA orchard, rowbranch TO regress_rb_picker;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, text), rowbranch.conflicts_from(text), rowbranch.merge(text) TO regress_rb_picker;
GRANT SELECT, INSERT, UPDATE, DELETE ON tree, branch, apple TO regress_rb_picker;
GRANT SELECT ON ladder TO regress_rb_picker;
SET ROLE regress_rb_picker;
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''mine'')', 'SELECT rowbranch.resolve(THERE, ''theirs'')');
RESET ROLE;
GRANT UPDATE, DELETE ON ladder TO regress_rb_picker;
ALTER TABLE ladder ENABLE ROW LEVEL SECURITY;
CREATE POLICY open ON ladder TO regress_rb_picker USING (id <> 1);
SET ROLE regress_rb_picker;
SELECT rows_after('b', 'SELECT rowbranch.resolve(THERE, ''mine'')');
RESET ROLE;
ALTER TABLE ladder DISABLE ROW LEVEL SECURITY;
DROP POLICY open ON ladder;
\echo == a plan stays where the branch does
CREATE FUNCTION planned() RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE 'planned'; RETURN 1; END $$;
SET plan_cache_mode = force_generic_plan;
PREPARE asked AS SELECT planned();
EXECUTE asked;
SET rowbranch.branch = 'main';
EXECUTE asked;
SET rowbranch.branch = 'b';
EXECUTE asked;
SET rowbranch.branch = 'b';
EXECUTE asked;
RESET rowbranch.branch;
EXECUTE asked;
RESET plan_cache_mode;
SELECT rowbranch.drop_branch('b');
\echo == a row that both changed and none references, deleted there with the one it references
CREATE TABLE nest (id integer PRIMARY KEY, tree integer REFERENCES tree ON DELETE CASCADE, note text);
INSERT INTO nest VALUES (1, 5, 'made'), (2, 5, 'made');
SELECT rowbranch.enable('nest'), rowbranch.create_branch('c');
SET rowbranch.branch = 'c';
DELETE FROM tree WHERE id = 5;
RESET rowbranch.branch;
UPDATE tree SET note = 'here' WHERE id = 5;
UPDATE nest SET note = 'here' WHERE id = 1;
SELECT rowbranch.resolve('c', 'theirs');
SELECT rows_here(), count(*) FROM nest;
SELECT rowbranch.merge('c');
SELECT rowbranch.drop_branch('c');
\echo == a merge looks each row up among the decisions and does not compare it with all
CREATE FUNCTION most_rows_of_a_step(statement text) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'most_rows_of_a_step';
INSERT INTO tree SELECT n, n, 'made' FROM generate_series(101, 500) AS n;
INSERT INTO branch SELECT n, n, 'made' FROM generate_series(101, 500) AS n;
SELECT rowbranch.create_branch('d');
SET rowbranch.branch = 'd';
DELETE FROM tree WHERE id > 100;
RESET rowbranch.branch;
UPDATE tree SET note = 'here' WHERE id > 100;
UPDATE branch SET note = 'here' WHERE id > 100;
SELECT rowbranch.resolve('d', 'mine');
SELECT most_rows_of_a_step('SELECT rowbranch.merge_from(''d'')') <= 20000 AS no_step_compares_each_with_all;
SELECT rowbranch.drop_branch('d');
SET client_min_messages = warning;
DROP SCHEMA orchard CASCADE;
DROP OWNED BY regress_rb_picker;
DROP ROLE regress_rb_picker;
