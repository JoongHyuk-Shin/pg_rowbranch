\set VERBOSITY terse
CREATE SCHEMA harbour;
SET search_path = harbour;
CREATE TABLE owner (town integer, id integer, code integer UNIQUE, name text, PRIMARY KEY (town, id));
CREATE TABLE boat (id integer PRIMARY KEY, town integer, owner integer, name text, seen integer, FOREIGN KEY (town, owner) REFERENCES owner ON DELETE CASCADE);
CREATE TABLE sail (id integer PRIMARY KEY, boat integer REFERENCES boat ON DELETE CASCADE, up integer REFERENCES sail ON DELETE CASCADE DEFERRABLE);
CREATE TABLE note (id integer PRIMARY KEY, town integer, owner integer, FOREIGN KEY (town, owner) REFERENCES owner ON DELETE SET NULL (owner));
CREATE TABLE fee (id integer PRIMARY KEY, code integer DEFAULT 0 REFERENCES owner (code) ON DELETE SET DEFAULT);
CREATE TABLE debt (id integer PRIMARY KEY, code integer REFERENCES owner (code));
INSERT INTO owner VALUES (0, 0, 0, 'none'), (1, 1, 1, 'ann'), (2, 1, 21, 'bob'), (1, 3, 3, 'cy');
INSERT INTO boat VALUES (1, 1, 1, 'made', 1);
INSERT INTO sail VALUES (1, 1, NULL), (2, NULL, 1), (3, NULL, 2);
INSERT INTO note VALUES (1, 1, 1);
INSERT INTO fee VALUES (1, 1);
SELECT rowbranch.enable(name) FROM unnest('{owner,boat,sail,note,fee,debt}'::regclass[]) AS name;
SELECT rowbranch.set_merge_rule('boat', 'seen', 'mine');
SELECT rowbranch.create_branch('b');
CREATE FUNCTION harbour() RETURNS text LANGUAGE sql AS $$
    SELECT concat_ws('; ', (SELECT 'owners ' || string_agg(format('%s/%s %s', town, id, name), ', ' ORDER BY town, id) FROM owner WHERE id <> 0),
                     (SELECT 'boats ' || string_agg(format('%s of %s/%s %s', id, town, coalesce(owner::text, '-'), name), ', ' ORDER BY id) FROM boat), (SELECT 'sails ' || string_agg(id::text, ' ' ORDER BY id) FROM sail),
                     (SELECT 'notes ' || string_agg(format('%s of %s/%s', id, town, coalesce(owner::text, '-')), ', ' ORDER BY id) FROM note), (SELECT 'fees ' || string_agg(format('%s to %s', id, code), ', ' ORDER BY id) FROM fee),
                     (SELECT 'debts ' || string_agg(format('%s to %s', id, code), ', ' ORDER BY id) FROM debt))
$$;
CREATE FUNCTION tried(taker text, giver text, on_taker text, on_giver text, calls text[]) RETURNS TABLE (nth bigint, called text, answer text) LANGUAGE plpgsql AS $$
DECLARE
    detail text;
    hint text;
BEGIN
    BEGIN
        PERFORM set_config('rowbranch.branch', giver, true);
        EXECUTE on_giver;
        PERFORM set_config('rowbranch.branch', taker, true);
        EXECUTE on_taker;
        FOR nth, called IN SELECT u.place, u.said FROM unnest(calls) WITH ORDINALITY AS u(said, place) ORDER BY u.place LOOP
            BEGIN
                EXECUTE format(CASE WHEN called ~ '^(theirs|mine|undecided) ' THEN 'SELECT rowbranch.resolve(%1$L, ' || regexp_replace(called, '^(\w+) (\w+) (.*)$', '''\2'', ''{\3}'', ''\1''') || ')'
                                    WHEN called = 'merge' THEN CASE taker WHEN 'main' THEN 'SELECT rowbranch.merge(%1$L)' ELSE 'SELECT rowbranch.merge_from(%1$L)' END ELSE called END, giver);
                SET CONSTRAINTS ALL IMMEDIATE;
                answer := harbour();
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, hint = PG_EXCEPTION_HINT;
                answer := concat_ws(' | ', SQLSTATE || ' ' || SQLERRM, nullif(detail, ''), CASE current_setting('shown.hints', true) WHEN 'on' THEN hint END);
            END;
            answer := replace(replace(replace(replace(answer, '"' || taker || '"', 'HERE'), '"' || giver || '"', 'THERE'), '''' || giver || '''', 'THERE'), 'on ' || taker, 'HERE');
            RETURN NEXT;
        END LOOP;
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
    PERFORM set_config('rowbranch.branch', 'main', true);
END
$$;
CREATE FUNCTION both_ways(on_taker text, on_giver text, VARIADIC calls text[]) RETURNS TABLE (called text, answer text) LANGUAGE sql AS $$
    SELECT one.called, one.answer || CASE WHEN one.answer = other.answer THEN '' ELSE ' BUT THE OTHER WAY ' || other.answer END
      FROM tried('main', 'b', on_taker, on_giver, calls) AS one JOIN tried('b', 'main', on_taker, on_giver, calls) AS other USING (nth) ORDER BY nth
$$;
\pset format unaligned
\pset tuples_only on
\pset fieldsep ' -> '
\set renames_ann 'UPDATE owner SET name = ''anna'' WHERE id = 1 AND town = 1; '
\set ann_leaves 'DELETE FROM owner WHERE id = 1 AND town = 1; '
\set take_ann 'theirs owner "town": 1, "id": 1'

\echo == what the delete of the other side took along goes along
SELECT * FROM both_ways(:'renames_ann', :'ann_leaves', :'take_ann', 'merge');
SELECT * FROM both_ways('UPDATE sail SET boat = NULL WHERE id = 1', 'DELETE FROM sail WHERE id = 1', 'theirs sail "id": 1');
\echo a column with a rule is no change of the row
SELECT * FROM both_ways(:'renames_ann' || 'UPDATE boat SET seen = 2', :'ann_leaves', :'take_ann');

\echo == a row that the other side gave to another row goes to that one, and keeps what it has here
SELECT * FROM both_ways(:'renames_ann' || 'UPDATE boat SET name = ''here''', 'UPDATE boat SET town = 2; UPDATE note SET town = 2; UPDATE fee SET code = 3; ' || :'ann_leaves', :'take_ann', 'merge');
SELECT * FROM both_ways(:'renames_ann', 'UPDATE boat SET owner = NULL; ' || :'ann_leaves', :'take_ann');
\echo the other row is not here
SET shown.hints = on;
SELECT * FROM both_ways(:'renames_ann', 'INSERT INTO owner VALUES (1, 5, 5, ''eve''); UPDATE boat SET owner = 5; ' || :'ann_leaves', :'take_ann', 'INSERT INTO owner VALUES (1, 5, 5, ''eve'')', :'take_ann');

\echo == a row that the other side did not delete stops it
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO boat VALUES (2, 1, 1, ''here''), (3, 1, 1, ''here'')', :'ann_leaves', :'take_ann', 'DELETE FROM boat WHERE id IN (2, 3)', :'take_ann');
RESET shown.hints;
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO boat SELECT n, 1, 1, ''here'' FROM generate_series(2, 12) AS n', :'ann_leaves', :'take_ann');
\echo under a row that goes along
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO sail VALUES (4, 1)', :'ann_leaves', :'take_ann');
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO sail VALUES (4, NULL, 3)', :'ann_leaves', :'take_ann');
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO note VALUES (2, 1, 1)', :'ann_leaves', :'take_ann');
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO debt VALUES (2, 1)', :'ann_leaves', :'take_ann');
\echo both changed it, and it is decided first
SELECT * FROM both_ways(:'renames_ann' || 'UPDATE boat SET name = ''here''', :'ann_leaves', :'take_ann', 'theirs boat "id": 1', :'take_ann', 'merge');
\echo each gave it to another row, in another column of the key
SELECT * FROM both_ways('UPDATE owner SET name = ''cyd'' WHERE id = 3; UPDATE boat SET owner = 3; INSERT INTO owner VALUES (2, 3, 23, ''nobody chose'')', 'UPDATE boat SET town = 2; DELETE FROM owner WHERE id = 3', 'theirs owner "town": 1, "id": 3');
\echo decided to stay here, and taken back
SELECT * FROM both_ways(:'renames_ann', :'ann_leaves', 'mine boat "id": 1', :'take_ann', 'undecided boat "id": 1', :'take_ann');
SELECT * FROM both_ways(:'renames_ann', :'ann_leaves', 'mine note "id": 1', :'take_ann');
\echo another row took the value there
SELECT * FROM both_ways(:'renames_ann', 'UPDATE fee SET code = 0; ' || :'ann_leaves' || 'UPDATE owner SET code = 1 WHERE id = 3; UPDATE fee SET code = 1', :'take_ann');

\echo == a value that another row still has here is not taken
SELECT * FROM both_ways('UPDATE owner SET code = 22 WHERE town = 2', 'UPDATE owner SET code = 33 WHERE id = 3; UPDATE owner SET code = 3 WHERE town = 2', 'theirs owner "town": 2, "id": 1');

\echo == the rights and the policies of the role count for the rows that go along
CREATE ROLE regress_rb_mate;
GRANT USAGE ON SCHEMA harbour, rowbranch TO regress_rb_mate;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_mate;
GRANT SELECT, INSERT, UPDATE, DELETE ON owner, sail, note, fee, debt TO regress_rb_mate;
GRANT SELECT, INSERT, UPDATE ON boat TO regress_rb_mate;
SET ROLE regress_rb_mate;
SELECT * FROM both_ways(:'renames_ann', :'ann_leaves', :'take_ann');
RESET ROLE;
GRANT DELETE ON boat TO regress_rb_mate;
GRANT CREATE ON SCHEMA harbour TO regress_rb_mate;
REVOKE UPDATE ON fee FROM regress_rb_mate;
CREATE FUNCTION as_the_mate(taker text, giver text, on_taker text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    said text;
    detail text;
BEGIN
    PERFORM set_config('rowbranch.branch', giver, true);
    DELETE FROM owner WHERE id = 1 AND town = 1;
    PERFORM set_config('rowbranch.branch', taker, true);
    UPDATE owner SET name = 'anna' WHERE id = 1 AND town = 1;
    EXECUTE on_taker;
    SET LOCAL ROLE regress_rb_mate;
    PERFORM rowbranch.resolve(giver, 'owner', '{"town": 1, "id": 1}', 'theirs');
    SET LOCAL ROLE NONE;
    said := harbour();
    RAISE EXCEPTION USING ERRCODE = 'RB000';
EXCEPTION WHEN SQLSTATE 'RB000' THEN
    RETURN said;
WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL;
    RETURN concat_ws(' | ', SQLSTATE || ' ' || SQLERRM, detail);
END
$$;
SELECT as_the_mate('main', 'b', '');
GRANT UPDATE ON fee TO regress_rb_mate;
ALTER TABLE boat ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION name_of_a_hidden_boat() RETURNS text LANGUAGE sql AS $$ SELECT 'hidden' $$;
CREATE FUNCTION is_open(name text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RETURN name <> name_of_a_hidden_boat(); END $$;
CREATE POLICY open ON boat TO regress_rb_mate USING (is_open(name));
CREATE POLICY kept ON boat AS RESTRICTIVE FOR DELETE TO regress_rb_mate USING (name <> 'kept');
SELECT as_the_mate('main', 'b', '');
SELECT as_the_mate('main', 'b', 'INSERT INTO boat VALUES (2, 1, 1, ''hidden'')'), as_the_mate('b', 'main', 'INSERT INTO boat VALUES (2, 1, 1, ''hidden''), (3, 1, 1, ''here'')');
UPDATE boat SET name = 'kept';
SELECT rowbranch.create_branch('late');
SELECT as_the_mate('main', 'late', '');
DROP POLICY kept ON boat;
UPDATE boat SET name = 'hidden';
SELECT rowbranch.create_branch('later');
SELECT as_the_mate('main', 'later', '');
UPDATE boat SET name = 'made';
\echo given to another row where the role does not see it
SELECT rowbranch.create_branch('last');
SET rowbranch.branch = 'last';
UPDATE boat SET town = 2, name = 'hidden';
RESET rowbranch.branch;
SELECT as_the_mate('main', 'last', '');
DROP POLICY open ON boat;
ALTER TABLE boat DISABLE ROW LEVEL SECURITY;
\echo in a table that the role cannot read
REVOKE SELECT ON boat FROM regress_rb_mate;
SELECT as_the_mate('main', 'b', 'INSERT INTO boat VALUES (2, 1, 1, ''here'')');

\echo == a session that asks no foreign key deletes the row alone with what goes along
SET session_replication_role = replica;
SELECT * FROM both_ways(:'renames_ann' || 'INSERT INTO boat VALUES (2, 1, 1, ''here'')', :'ann_leaves' || '; DELETE FROM boat; DELETE FROM sail; UPDATE note SET owner = NULL; UPDATE fee SET code = 0', :'take_ann');
RESET session_replication_role;

\echo == a key with RESTRICT lets a row go along that the other side gave to another row
BEGIN;
ALTER TABLE debt DROP CONSTRAINT debt_code_fkey, ADD CONSTRAINT debt_code_fkey FOREIGN KEY (code) REFERENCES owner (code) ON DELETE RESTRICT;
INSERT INTO debt VALUES (1, 1);
SET rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT * FROM both_ways(:'renames_ann', 'UPDATE debt SET code = 3; ' || :'ann_leaves', :'take_ann', 'merge');
ROLLBACK;

\echo == a decision about another column leaves the reference to the merge
BEGIN;
ALTER TABLE note ADD COLUMN said text;
CREATE FUNCTION notes() RETURNS text LANGUAGE sql AS $$
    SELECT concat('notes ', (SELECT string_agg(concat_ws(' ', id, 'of', owner, said), ', ' ORDER BY id) FROM note), '; asked about ', (SELECT string_agg(concat(pk, columns), ', ') FROM rowbranch.conflicts_from('b')))
$$;
SET rowbranch.branch = 'b';
UPDATE note SET said = 'there';
DELETE FROM owner WHERE id = 1 AND town = 1;
RESET rowbranch.branch;
UPDATE note SET said = 'here';
SELECT notes();
SELECT rowbranch.resolve('b', 'note', '{"id": 1}', 'mine');
SELECT notes();
SELECT rowbranch.merge('b');
SELECT notes();
ROLLBACK;

\echo == no trigger of a row that goes along fires
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE WARNING '% of %', TG_OP, TG_TABLE_NAME; RETURN coalesce(NEW, OLD); END $$;
SET rowbranch.branch = 'late';
DELETE FROM owner WHERE id = 1 AND town = 1;
RESET rowbranch.branch;
UPDATE owner SET name = 'anna' WHERE id = 1 AND town = 1;
CREATE TRIGGER say BEFORE UPDATE OR DELETE ON sail FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER say AFTER UPDATE OR DELETE ON fee FOR EACH ROW EXECUTE FUNCTION say();
UPDATE boat SET name = 'kept';
SELECT rowbranch.resolve('late', 'owner', '{"town": 1, "id": 1}', 'theirs');
SELECT harbour();
SELECT rowbranch.merge('late');

SELECT count(rowbranch.drop_branch(name)) FROM rowbranch.branches() WHERE name <> 'main';
SET client_min_messages = warning;
DROP SCHEMA harbour CASCADE;
DROP OWNED BY regress_rb_mate;
DROP ROLE regress_rb_mate;
