\set SHOW_CONTEXT never
CREATE ROLE regress_rb_ann;
CREATE ROLE regress_rb_keeper;
CREATE ROLE regress_rb_auditor BYPASSRLS;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_ann, regress_rb_keeper, regress_rb_auditor;
GRANT EXECUTE ON FUNCTION rowbranch.drop_branch(text), rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text), rowbranch.conflicts_from(text), rowbranch.decided_from(text),
    rowbranch.merge_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.history(regclass, jsonb) TO regress_rb_ann, regress_rb_keeper, regress_rb_auditor;

CREATE FUNCTION tried(change_of_the_branch text, change_of_main text, session text, call text, shown text DEFAULT NULL, asking name DEFAULT 'regress_rb_ann') RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    outcome text;
    told text;
    rows_shown text;
BEGIN
    BEGIN
        PERFORM rowbranch.create_branch('t');
        PERFORM set_config('rowbranch.branch', 't', true);
        EXECUTE coalesce(change_of_the_branch, 'SELECT 1');
        PERFORM set_config('rowbranch.branch', 'main', true);
        EXECUTE coalesce(change_of_main, 'SELECT 1');
        PERFORM set_config('rowbranch.branch', session, true);
        PERFORM set_config('role', asking, true);
        EXECUTE format('SELECT string_agg(answer::text, '' '' ORDER BY answer::text) FROM (%s) AS answered(answer)', call) INTO outcome;
        PERFORM set_config('role', 'none', true);
        IF shown IS NOT NULL THEN
            EXECUTE format('SELECT string_agg(r::text, '' '' ORDER BY r::text) FROM (%s) r', shown) INTO rows_shown;
        END IF;
        RAISE EXCEPTION USING ERRCODE = 'ZZ001', MESSAGE = concat_ws(' and then ', outcome, rows_shown);
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS outcome = MESSAGE_TEXT, told = PG_EXCEPTION_DETAIL;
        IF SQLSTATE = 'ZZ001' THEN
            RETURN outcome;
        END IF;
        RETURN concat_ws(' / ', SQLSTATE || ' ' || outcome, CASE WHEN SQLSTATE <> '42883' THEN nullif(told, '') END);
    END;
END
$$;

\echo == rights are asked for the tables a branch changed, not for those it only locked
CREATE TABLE par (id integer PRIMARY KEY, name text);
CREATE TABLE kid (id integer PRIMARY KEY, par_id integer REFERENCES par, note text);
INSERT INTO par VALUES (1, 'one'), (2, 'two');
INSERT INTO kid VALUES (1, 1, 'first');
GRANT SELECT, INSERT, UPDATE, DELETE ON kid TO regress_rb_ann;
GRANT SELECT ON par TO regress_rb_ann;
SELECT rowbranch.enable('par'), rowbranch.enable('kid');
SELECT call, tried('INSERT INTO kid VALUES (2, 1, ''new'')', 'INSERT INTO kid VALUES (3, 2, ''of main'')', session, call, 'SELECT * FROM kid') AS only_locked,
       tried('INSERT INTO kid VALUES (2, 1, ''new''); UPDATE par SET name = ''uno'' WHERE id = 1', NULL, session, call) AS changed
  FROM (VALUES (1, 'main', 'SELECT pk FROM rowbranch.diff(''t'')'),
               (2, 'main', 'SELECT pk FROM rowbranch.conflicts(''t'')'),
               (3, 'main', 'SELECT pk FROM rowbranch.conflicts_from(''t'')'),
               (4, 'main', 'SELECT rowbranch.merge(''t'')'),
               (5, 't', 'SELECT rowbranch.merge_from(''main'')'),
               (6, 'main', 'SELECT rowbranch.drop_branch(''t'')')) AS calls(nth, session, call) ORDER BY nth;
ALTER TABLE par ENABLE ROW LEVEL SECURITY;
SELECT tried('INSERT INTO kid VALUES (2, 1, ''new'')', NULL, 'main', 'SELECT rowbranch.merge(''t'')') AS only_locked_under_a_policy,
       tried('UPDATE par SET name = ''uno'' WHERE id = 1', NULL, 'main', 'SELECT rowbranch.merge(''t'')') AS a_hidden_row_without_a_right;
SET row_security = off;
SELECT call, tried('INSERT INTO kid VALUES (2, 1, ''new'')', NULL, 'main', call) AS only_locked_under_a_policy
  FROM (VALUES (1, 'SELECT pk FROM rowbranch.diff(''t'')'), (2, 'SELECT rowbranch.merge(''t'')'), (3, 'SELECT rowbranch.drop_branch(''t'')')) AS calls(nth, call) ORDER BY nth;
RESET row_security;

\echo == a role that may not read a table is not told whether a branch changed it, whoever wrote there and through whatever
CREATE TABLE pay (id integer PRIMARY KEY, who text, salary integer);
INSERT INTO pay VALUES (1, 'ann', 7342), (2, 'boss', 9000);
CREATE TABLE pay_of_others (LIKE pay INCLUDING ALL);
INSERT INTO pay_of_others TABLE pay;
CREATE TABLE pay_under_a_policy (LIKE pay INCLUDING ALL);
INSERT INTO pay_under_a_policy TABLE pay;
GRANT SELECT (id, who), UPDATE (salary) ON pay TO regress_rb_ann;
GRANT SELECT (id, who), UPDATE (salary), DELETE ON pay_under_a_policy TO regress_rb_ann;
ALTER TABLE pay_under_a_policy ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON pay_under_a_policy FOR SELECT USING (true);
CREATE POLICY updates ON pay_under_a_policy FOR UPDATE USING (true);
CREATE POLICY deletes ON pay_under_a_policy FOR DELETE USING (who = 'ann');
SELECT rowbranch.enable('pay'), rowbranch.enable('pay_of_others'), rowbranch.enable('pay_under_a_policy');
SELECT tbl, call, tried(format('UPDATE %s SET salary = 1 WHERE id = 2', tbl), NULL, session, call) AS another_value, tried(format('UPDATE %s SET salary = 9000 WHERE id = 2', tbl), NULL, session, call) AS the_value_there
  FROM (VALUES ('pay'), ('pay_of_others')) AS tables(tbl)
 CROSS JOIN (VALUES (1, 'main', 'SELECT pk FROM rowbranch.diff(''t'')'),
                    (2, 'main', 'SELECT pk FROM rowbranch.conflicts(''t'')'),
                    (3, 'main', 'SELECT pk FROM rowbranch.conflicts_from(''t'')'),
                    (4, 'main', 'SELECT rowbranch.merge(''t'')'),
                    (5, 't', 'SELECT rowbranch.merge_from(''main'')'),
                    (6, 'main', 'SELECT rowbranch.drop_branch(''t'')')) AS calls(nth, session, call) ORDER BY tbl, nth;
SELECT id, salary, tried(format('UPDATE pay_under_a_policy SET salary = %s WHERE id = %s', salary, id), NULL, 'main', 'SELECT rowbranch.drop_branch(''t'')') AS drop_branch
  FROM (VALUES (1, 1), (1, 7342), (2, 1), (2, 9000)) AS values_written(id, salary) ORDER BY id, salary;

\echo == each command of a policy: "deny" names the commands the policies keep from a row, r(ead), a(dd), u(pdate), w(rite as updated), d(elete)
CREATE TABLE marked (id integer PRIMARY KEY, gone text, deny text NOT NULL, note text, memo text);
ALTER TABLE marked DROP COLUMN gone;
INSERT INTO marked SELECT nth, deny, 'note', 'memo' FROM (VALUES (1, ''), (2, 'r'), (3, 'a'), (4, 'u'), (5, 'w'), (6, 'd')) AS rows(nth, deny);
GRANT SELECT, INSERT, UPDATE, DELETE ON marked TO regress_rb_ann, regress_rb_auditor;
ALTER TABLE marked ENABLE ROW LEVEL SECURITY;
CREATE POLICY reads ON marked FOR SELECT USING (strpos(deny, 'r') = 0);
CREATE POLICY adds ON marked FOR INSERT WITH CHECK (strpos(deny, 'a') = 0);
CREATE POLICY updates ON marked FOR UPDATE USING (strpos(deny, 'u') = 0) WITH CHECK (strpos(deny, 'w') = 0);
CREATE POLICY deletes ON marked FOR DELETE USING (strpos(deny, 'd') = 0);
SELECT rowbranch.enable('marked');
CREATE TEMP TABLE changes (nth serial, change text);
INSERT INTO changes (change) VALUES
    ('UPDATE marked SET note = ''new'' WHERE id = 1'),
    ('UPDATE marked SET note = ''new'' WHERE id = 2'),
    ('UPDATE marked SET note = ''new'' WHERE id = 3'),
    ('UPDATE marked SET note = ''new'' WHERE id = 4'),
    ('UPDATE marked SET note = ''new'' WHERE id = 5'),
    ('UPDATE marked SET note = ''new'' WHERE id = 6'),
    ('UPDATE marked SET deny = ''r'' WHERE id = 1'),
    ('UPDATE marked SET deny = '''' WHERE id = 5'),
    ('UPDATE marked SET deny = '''' WHERE id = 6'),
    ('INSERT INTO marked VALUES (7, ''r'', ''new'')'),
    ('INSERT INTO marked VALUES (7, ''a'', ''new'')'),
    ('INSERT INTO marked VALUES (7, ''uwd'', ''new'')'),
    ('DELETE FROM marked WHERE id = 2'),
    ('DELETE FROM marked WHERE id = 5'),
    ('DELETE FROM marked WHERE id = 6'),
    ('UPDATE marked SET note = ''new'' WHERE id IN (1, 2)');
SELECT change, tried(change, NULL, 'main', 'SELECT coalesce(old_row, new_row) FROM rowbranch.diff(''t'')') AS diff FROM changes ORDER BY nth;
SELECT change, tried(change, NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM marked WHERE note = ''new'' OR deny <> ''''') AS merge FROM changes ORDER BY nth;
SELECT change, tried(NULL, change, 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT * FROM marked WHERE note = ''new'' OR deny <> ''''') AS merge_from FROM changes ORDER BY nth;
SELECT change, tried(change, NULL, 'main', 'SELECT rowbranch.drop_branch(''t'')', 'SELECT name FROM rowbranch.branches()') AS drop_branch FROM changes ORDER BY nth;

\echo == rows that both sides changed
CREATE TEMP TABLE both_changed (nth serial, of_the_branch text, of_main text);
INSERT INTO both_changed (of_the_branch, of_main) VALUES
    ('UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET note = ''main'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 2', 'UPDATE marked SET note = ''main'' WHERE id = 2'),
    ('UPDATE marked SET note = ''branch'', deny = ''r'' WHERE id = 1', 'UPDATE marked SET note = ''main'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET note = ''main'', deny = ''r'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'', deny = '''' WHERE id = 2', 'UPDATE marked SET note = ''main'', deny = '''' WHERE id = 2'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET note = ''main'' WHERE id IN (1, 2)'),
    ('UPDATE marked SET note = ''branch'' WHERE id IN (1, 2)', 'UPDATE marked SET note = ''main'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET memo = ''main'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 2', 'UPDATE marked SET memo = ''main'' WHERE id = 2'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET deny = ''u'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 2', 'UPDATE marked SET note = ''branch'' WHERE id = 2'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 2', 'UPDATE marked SET note = ''main'' WHERE id = 1'),
    ('UPDATE marked SET note = ''branch'' WHERE id = 2', 'DELETE FROM marked WHERE id = 2'),
    ('DELETE FROM marked WHERE id IN (1, 2)', 'DELETE FROM marked WHERE id IN (1, 2)'),
    ('INSERT INTO marked VALUES (7, '''', ''branch'')', 'INSERT INTO marked VALUES (7, ''r'', ''main'')'),
    ('DELETE FROM marked WHERE id = 6', 'UPDATE marked SET note = ''main'' WHERE id = 1');
SELECT of_the_branch, of_main, tried(of_the_branch, of_main, 'main', 'SELECT pk FROM rowbranch.conflicts(''t'')') AS conflicts,
       tried(of_the_branch, of_main, 'main', 'SELECT pk FROM rowbranch.conflicts_from(''t'')') AS conflicts_from FROM both_changed ORDER BY nth;
SELECT of_the_branch, of_main, tried(of_the_branch, of_main, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM marked WHERE id IN (1, 2, 6, 7)') AS merge FROM both_changed ORDER BY nth;
SELECT of_the_branch, of_main, tried(of_the_branch, of_main, 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT * FROM marked WHERE id IN (1, 2, 6, 7)') AS merge_from FROM both_changed ORDER BY nth;

SELECT tried(NULL, 'INSERT INTO marked VALUES (7, '''', ''main''); SELECT rowbranch.create_tag(''between''); DELETE FROM marked WHERE id = 7', 't', 'SELECT rowbranch.merge_from(''main'')') AS made_and_deleted_on_main;
SELECT tried('UPDATE marked SET memo = ''branch'' WHERE id = 2', 'UPDATE marked SET note = ''main'' WHERE id = 2; SELECT rowbranch.create_tag(''between''); UPDATE marked SET note = ''note'' WHERE id = 2', 't',
             'SELECT rowbranch.merge_from(''main'')') AS changed_and_changed_back_on_main;
SELECT tried('DELETE FROM marked WHERE id = 2', 'UPDATE marked SET note = ''main'' WHERE id = 1', 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT id, note FROM marked') AS deleted_beside_a_change_of_main;

\echo == a row that is kept as it is needs no policy
SELECT call, tried('INSERT INTO marked VALUES (7, ''a'', ''branch''), (8, '''', ''branch'')', 'INSERT INTO marked VALUES (7, '''', ''main'')', 'main', call, 'SELECT * FROM marked WHERE id > 6') AS answer
  FROM (VALUES ('SELECT rowbranch.merge(''t'') FROM rowbranch.resolve(''t'', ''marked'', ''{"id": 7}'', ''mine'')'),
               ('SELECT rowbranch.merge_from(''t'') FROM rowbranch.resolve(''t'', ''marked'', ''{"id": 7}'', ''mine'')')) AS calls(call);

\echo == a refusal does not tell which columns of a hidden row were changed
CREATE TEMP TABLE columns_changed (nth serial, of_the_branch text, of_main text, session text, call text);
INSERT INTO columns_changed (of_the_branch, of_main, session, call) VALUES
    ('UPDATE marked SET note = ''new'' WHERE id = 2', NULL, 'main', 'SELECT rowbranch.merge(''t'')'),
    ('UPDATE marked SET memo = ''new'' WHERE id = 2', NULL, 'main', 'SELECT rowbranch.merge(''t'')'),
    ('UPDATE marked SET memo = ''new'' WHERE id = 1', NULL, 'main', 'SELECT rowbranch.merge(''t'')'),
    (NULL, 'UPDATE marked SET note = ''new'' WHERE id = 2', 't', 'SELECT rowbranch.merge_from(''main'')'),
    (NULL, 'UPDATE marked SET memo = ''new'' WHERE id = 2', 't', 'SELECT rowbranch.merge_from(''main'')'),
    ('UPDATE marked SET note = ''new'' WHERE id = 2', 'UPDATE marked SET note = ''new'', memo = ''new'' WHERE id = 2', 't', 'SELECT rowbranch.merge_from(''main'')');
SELECT of_the_branch, of_main, call, tried(of_the_branch, concat_ws('; ', of_main, 'REVOKE UPDATE ON marked FROM regress_rb_ann; GRANT UPDATE (note) ON marked TO regress_rb_ann'), session, call) AS answer
  FROM columns_changed ORDER BY nth;

\echo == nor what was done to it, and one both sides deleted asks for no right
CREATE TEMP TABLE done_to_a_row (nth serial, change text, by_the_other_side text);
INSERT INTO done_to_a_row (change, by_the_other_side) VALUES
    ('UPDATE marked SET note = ''new'' WHERE id = 2', NULL),
    ('DELETE FROM marked WHERE id = 2', NULL),
    ('INSERT INTO marked VALUES (7, ''r'', ''new'')', NULL),
    ('DELETE FROM marked WHERE id = 2', 'DELETE FROM marked WHERE id = 2'),
    ('DELETE FROM marked WHERE id = 1', NULL),
    ('INSERT INTO marked VALUES (7, '''', ''new'')', NULL);
REVOKE INSERT, DELETE ON marked FROM regress_rb_ann;
SELECT change, by_the_other_side, tried(change, by_the_other_side, 'main', 'SELECT rowbranch.merge(''t'')') AS merge,
       tried(by_the_other_side, change, 't', 'SELECT rowbranch.merge_from(''main'')') AS merge_from FROM done_to_a_row ORDER BY nth;
GRANT INSERT, DELETE ON marked TO regress_rb_ann;

\echo == resolve() decides about the rows conflicts_from() lists
SELECT of_the_branch, of_main, kept, tried(of_the_branch, of_main, session, format('SELECT rowbranch.resolve(%L, ''marked'', ''{"id": %s}'', %L)', CASE session WHEN 't' THEN 'main' ELSE 't' END, id, kept),
                                           format('SELECT * FROM marked WHERE id = %s', id)) AS resolve
  FROM (VALUES (1, 'UPDATE marked SET note = ''branch'' WHERE id = 1', 'UPDATE marked SET note = ''main'' WHERE id = 1', 1, 'main'),
               (2, 'UPDATE marked SET note = ''branch'' WHERE id = 2', 'UPDATE marked SET note = ''main'' WHERE id = 2', 2, 'main'),
               (3, 'UPDATE marked SET note = ''branch'' WHERE id = 4', 'UPDATE marked SET note = ''main'' WHERE id = 4', 4, 'main'),
               (4, 'UPDATE marked SET note = ''branch'' WHERE id = 5', 'UPDATE marked SET note = ''main'' WHERE id = 5', 5, 'main'),
               (5, 'DELETE FROM marked WHERE id = 6', 'UPDATE marked SET note = ''main'' WHERE id = 6', 6, 'main'),
               (6, 'DELETE FROM marked WHERE id = 3', 'UPDATE marked SET note = ''main'' WHERE id = 3', 3, 't')) AS decided(nth, of_the_branch, of_main, id, session)
 CROSS JOIN (VALUES ('mine'), ('theirs')) AS sides(kept) ORDER BY nth, kept;
SELECT rowbranch.create_branch('decided');
SET rowbranch.branch = 'decided';
UPDATE marked SET note = 'branch' WHERE id IN (1, 2);
RESET rowbranch.branch;
UPDATE marked SET note = 'main' WHERE id IN (1, 2);
SELECT rowbranch.resolve('decided', 'marked', '{"id": 1}', 'mine'), rowbranch.resolve('decided', 'marked', '{"id": 2}', 'mine');
SET ROLE regress_rb_ann;
SELECT rowbranch.resolve('decided', 'marked', '{"id": 2}', 'undecided');
SELECT rowbranch.resolve('decided', 'marked', '{"id": 1}', 'undecided');
RESET ROLE;
SELECT pk FROM rowbranch.conflicts_from('decided');
SELECT rowbranch.drop_branch('decided');
UPDATE marked SET note = 'note' WHERE id IN (1, 2);

\echo == history() leaves out the versions the role could not read
SELECT rowbranch.create_tag('open');
UPDATE marked SET deny = 'r' WHERE id = 1;
SELECT rowbranch.create_tag('closed');
UPDATE marked SET deny = '' WHERE id = 2;
SET ROLE regress_rb_ann;
SELECT tag, row_seen FROM rowbranch.history('marked', '{"id": 1}');
SELECT tag, row_seen FROM rowbranch.history('marked', '{"id": 2}');
RESET ROLE;
UPDATE marked SET deny = '' WHERE id = 1;
UPDATE marked SET deny = 'r' WHERE id = 2;
SELECT rowbranch.drop_tag('open'), rowbranch.drop_tag('closed');

\echo == roles the policies do not apply to, and a session that asks for an error instead
SELECT asking, tried('UPDATE marked SET note = ''new'' WHERE id IN (1, 2)', NULL, 'main', call, NULL, asking) AS answer
  FROM (VALUES (1, 'SELECT pk FROM rowbranch.diff(''t'')'), (2, 'SELECT rowbranch.merge(''t'')')) AS calls(nth, call)
 CROSS JOIN (VALUES ('regress_rb_auditor'), ('regress_rb_ann')) AS roles(asking) ORDER BY nth, asking;
SET row_security = off;
SELECT call, tried('UPDATE marked SET note = ''new'' WHERE id = 1', NULL, session, call) AS answer
  FROM (VALUES (1, 'main', 'SELECT pk FROM rowbranch.diff(''t'')'), (2, 'main', 'SELECT rowbranch.merge(''t'')'), (3, 'main', 'SELECT rowbranch.drop_branch(''t'')'),
               (4, 'main', 'SELECT row_seen FROM rowbranch.history(''marked'', ''{"id": 1}'')')) AS calls(nth, session, call) ORDER BY nth;
RESET row_security;

\echo == the owner, under FORCE ROW LEVEL SECURITY; restrictive and permissive policies FOR ALL together
CREATE TABLE stock (id integer PRIMARY KEY, shelf text, sealed boolean);
INSERT INTO stock VALUES (1, 'low', false), (2, 'low', true), (3, 'high', false);
ALTER TABLE stock OWNER TO regress_rb_keeper;
ALTER TABLE stock ENABLE ROW LEVEL SECURITY;
CREATE POLICY low ON stock USING (shelf = 'low');
CREATE POLICY middle ON stock USING (shelf = 'middle');
CREATE POLICY open ON stock AS RESTRICTIVE USING (NOT sealed);
SELECT rowbranch.enable('stock');
CREATE TEMP TABLE of_the_owner (nth serial, change text);
INSERT INTO of_the_owner (change) VALUES ('UPDATE stock SET shelf = ''middle'' WHERE id = 1'), ('UPDATE stock SET shelf = ''high'' WHERE id = 1'), ('UPDATE stock SET shelf = ''middle'' WHERE id = 2'),
    ('DELETE FROM stock WHERE id = 3');
SELECT change, tried(change, NULL, 'main', 'SELECT pk FROM rowbranch.diff(''t'')', NULL, 'regress_rb_keeper') AS diff,
       tried(change, NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM stock', 'regress_rb_keeper') AS merge FROM of_the_owner ORDER BY nth;
ALTER TABLE stock FORCE ROW LEVEL SECURITY;
SELECT change, tried(change, NULL, 'main', 'SELECT pk FROM rowbranch.diff(''t'')', NULL, 'regress_rb_keeper') AS diff,
       tried(change, NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM stock', 'regress_rb_keeper') AS merge FROM of_the_owner ORDER BY nth;

\echo == a policy that reads another enabled table reads it on the branch of the session, and on the branch that is written
CREATE TABLE staff (member name PRIMARY KEY, shelf text);
INSERT INTO staff VALUES ('regress_rb_ann', 'low');
CREATE TABLE box (id integer PRIMARY KEY, shelf text, note text);
INSERT INTO box VALUES (1, 'low', 'a'), (2, 'high', 'b');
GRANT SELECT, UPDATE ON staff TO regress_rb_ann;
GRANT SELECT, INSERT, UPDATE, DELETE ON box TO regress_rb_ann;
CREATE FUNCTION is_mine(shelf text) RETURNS boolean LANGUAGE plpgsql STABLE AS $$ BEGIN RETURN shelf = (SELECT s.shelf FROM staff s WHERE s.member = current_user); END $$;
ALTER TABLE box ENABLE ROW LEVEL SECURITY;
SELECT rowbranch.enable('staff'), rowbranch.enable('box');
CREATE TEMP TABLE across (nth serial, session text, call text, shown text);
INSERT INTO across (session, call, shown) VALUES ('main', 'SELECT pk FROM rowbranch.diff(''t'')', NULL), ('t', 'SELECT pk FROM rowbranch.diff(''t'')', NULL),
    ('main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM box'), ('t', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM box'),
    ('main', 'SELECT rowbranch.drop_branch(''t'')', NULL);
CREATE POLICY shelved ON box USING (shelf = (SELECT s.shelf FROM staff s WHERE s.member = current_user));
SELECT session, call, tried('UPDATE staff SET shelf = ''high''; UPDATE box SET note = ''new'' WHERE id = 2', NULL, session, call, shown) AS moved_on_the_branch,
       tried('UPDATE box SET note = ''new'' WHERE id = 2', 'UPDATE staff SET shelf = ''high''', session, call, shown) AS moved_on_main FROM across ORDER BY nth;
SELECT tried('UPDATE staff SET shelf = ''high''', 'UPDATE box SET note = ''new'' WHERE id = 2', 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT * FROM box') AS taken_where_the_role_was_moved,
       tried(NULL, 'UPDATE staff SET shelf = ''high''; UPDATE box SET note = ''new'' WHERE id = 1', 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT * FROM box') AS moved_by_the_same_merge;
SELECT tried('UPDATE staff SET shelf = ''high''; UPDATE box SET note = ''new'' WHERE id = 1', NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM box') AS policies_as_before_the_merge;
DROP POLICY shelved ON box;
CREATE POLICY shelved ON box USING (is_mine(shelf));
SELECT session, call, tried('UPDATE staff SET shelf = ''high''; UPDATE box SET note = ''new'' WHERE id = 2', NULL, session, call, shown) AS moved_on_the_branch,
       tried('UPDATE box SET note = ''new'' WHERE id = 2', 'UPDATE staff SET shelf = ''high''', session, call, shown) AS moved_on_main FROM across ORDER BY nth;

\echo == between two branches
DROP POLICY shelved ON box;
CREATE POLICY shelved ON box USING (shelf = (SELECT s.shelf FROM staff s WHERE s.member = current_user));
SELECT rowbranch.create_branch('upper');
SELECT rowbranch.create_branch('lower', 'upper');
SET rowbranch.branch = 'lower';
UPDATE box SET note = 'lower' WHERE id = 2;
RESET rowbranch.branch;
SET ROLE regress_rb_ann;
SELECT pk FROM rowbranch.diff('lower');
SELECT rowbranch.merge('lower');
RESET ROLE;
SET rowbranch.branch = 'upper';
SELECT * FROM box ORDER BY id;
UPDATE staff SET shelf = 'high' WHERE member = 'regress_rb_ann';
SET ROLE regress_rb_ann;
SELECT rowbranch.merge('lower');
SELECT * FROM box ORDER BY id;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('lower'), rowbranch.drop_branch('upper');

\echo == every policy is asked before the first row is written, and not again
CREATE TABLE pass (member name PRIMARY KEY, shelf text, uses integer);
INSERT INTO pass VALUES ('regress_rb_ann', 'low', 0);
CREATE TABLE crate (id integer PRIMARY KEY, shelf text, note text, memo text);
INSERT INTO crate VALUES (1, 'low', 'note', 'memo'), (2, 'high', 'note', 'memo');
GRANT SELECT, UPDATE ON pass, crate TO regress_rb_ann;
CREATE FUNCTION may_fill(asked text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN RETURN asked = (SELECT p.shelf FROM pass p WHERE p.member = current_user); END $$;
ALTER TABLE crate ENABLE ROW LEVEL SECURITY;
CREATE POLICY every ON crate USING (true) WITH CHECK (may_fill(shelf));
SELECT rowbranch.enable('pass'), rowbranch.enable('crate');
SELECT id, call, tried(format('UPDATE pass SET %s; UPDATE crate SET note = ''branch'' WHERE id = %s', of_the_branch, id),
                       format('UPDATE pass SET %s; UPDATE crate SET memo = ''main'' WHERE id = %s', of_main, id), session, call, 'SELECT * FROM crate') AS answer
  FROM (VALUES (1), (2)) AS crates(id)
 CROSS JOIN (VALUES ('shelf = ''high''', 'uses = 1', 'main', 'SELECT rowbranch.merge(''t'')'), ('uses = 1', 'shelf = ''high''', 't', 'SELECT rowbranch.merge_from(''main'')')) AS calls(of_the_branch, of_main, session, call)
 ORDER BY id, call;

\echo == a call asks once whether the role sees a row, so a row that comes into sight meanwhile is written whole or not at all
CREATE SEQUENCE askings;
CREATE TABLE opening (id integer PRIMARY KEY, a text, b text);
INSERT INTO opening VALUES (1, 'a', 'b'), (2, 'a', 'b');
CREATE TABLE opening_by_column (LIKE opening INCLUDING ALL);
INSERT INTO opening_by_column TABLE opening;
GRANT SELECT, UPDATE ON opening TO regress_rb_ann;
GRANT SELECT, UPDATE (b) ON opening_by_column TO regress_rb_ann;
CREATE FUNCTION is_open(asked integer) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN RETURN asked = 2 OR nextval('askings') > 100; END $$;
ALTER TABLE opening ENABLE ROW LEVEL SECURITY;
CREATE POLICY opens ON opening USING (is_open(id));
ALTER TABLE opening_by_column ENABLE ROW LEVEL SECURITY;
CREATE POLICY opens ON opening_by_column USING (is_open(id));
SELECT rowbranch.enable('opening'), rowbranch.enable('opening_by_column');
SELECT DISTINCT tbl, nth, call, answer
  FROM (VALUES ('opening'), ('opening_by_column')) AS tables(tbl)
 CROSS JOIN (VALUES (1, 'main', 'SELECT rowbranch.merge(''t'')'), (2, 'main', 'SELECT rowbranch.merge_from(''t'')'), (3, 't', 'SELECT rowbranch.merge_from(''main'')')) AS calls(nth, session, call)
 CROSS JOIN generate_series(0, 12) AS hidden_for(askings)
 CROSS JOIN LATERAL format('UPDATE %1$s SET a = ''new'' WHERE id = 1; UPDATE %1$s SET b = ''new'' WHERE id = 2', tbl) AS change
 CROSS JOIN LATERAL tried(CASE session WHEN 'main' THEN change END, concat_ws('; ', CASE session WHEN 't' THEN change END, format('SELECT setval(''askings'', %s)', 100 - askings)), session, call,
                          format('SELECT * FROM %s', tbl)) AS answer
 ORDER BY tbl, nth, answer;
SELECT DISTINCT nth, call, answer
  FROM (VALUES (1, 'main', 'SELECT rowbranch.merge(''t'')'), (2, 't', 'SELECT rowbranch.merge_from(''main'')')) AS calls(nth, session, call)
 CROSS JOIN generate_series(0, 12) AS hidden_for(askings)
 CROSS JOIN LATERAL (VALUES ('UPDATE opening_by_column SET b = ''new'' WHERE id = 1', 'UPDATE opening_by_column SET a = ''new'', b = ''new'' WHERE id = 1')) AS changes(of_one_side, of_the_other)
 CROSS JOIN LATERAL tried(CASE session WHEN 'main' THEN of_the_other ELSE of_one_side END,
                          concat_ws('; ', CASE session WHEN 'main' THEN of_one_side ELSE of_the_other END, format('SELECT setval(''askings'', %s)', 100 - askings)), session, call, 'SELECT * FROM opening_by_column') AS answer
 ORDER BY nth, answer;

GRANT INSERT ON opening_by_column TO regress_rb_ann;
SELECT setval('askings', 100);
SELECT tried('UPDATE opening_by_column SET b = ''new'' WHERE id = 1; INSERT INTO opening_by_column VALUES (3, ''a'', ''b'')', NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM opening_by_column') AS updated_beside_an_insert;
\echo == a row that changes after the policies were asked about it is not written
CREATE TABLE slot (id integer PRIMARY KEY, note text, memo text);
INSERT INTO slot VALUES (1, 'note', 'memo');
GRANT SELECT, UPDATE ON slot TO regress_rb_ann;
CREATE FUNCTION changes_it_meanwhile(asked integer) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN UPDATE slot SET memo = memo || '+' WHERE id = asked; RETURN true; END $$;
ALTER TABLE slot ENABLE ROW LEVEL SECURITY;
CREATE POLICY changing ON slot USING (true) WITH CHECK (changes_it_meanwhile(id));
SELECT rowbranch.enable('slot');
SELECT of_main, tried('UPDATE slot SET note = ''branch''', of_main, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT * FROM slot') AS merge
  FROM (VALUES (1, NULL), (2, 'UPDATE slot SET memo = ''main''')) AS changes(nth, of_main) ORDER BY nth;

\echo == no expression of a table is computed from a row the policies hide
CREATE FUNCTION heard(given text) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF current_user = 'regress_rb_ann' THEN
        RAISE NOTICE 'computed from "%" under the search path %', given, current_setting('search_path');
    END IF;
    RETURN true;
END
$$;
DO $$
DECLARE
    shape text;
BEGIN
    FOREACH shape IN ARRAY ARRAY['plain', 'stored', 'checked', 'unique', 'partial'] LOOP
        EXECUTE format('CREATE TABLE slip_%s (id integer PRIMARY KEY, who text, note text, memo text)', shape);
        CASE shape
            WHEN 'plain' THEN NULL;
            WHEN 'stored' THEN ALTER TABLE slip_stored ADD COLUMN is_heard boolean GENERATED ALWAYS AS (heard(note)) STORED;
            WHEN 'checked' THEN ALTER TABLE slip_checked ADD CHECK (heard(note));
            WHEN 'unique' THEN CREATE UNIQUE INDEX ON slip_unique (id, heard(note));
            WHEN 'partial' THEN CREATE INDEX ON slip_partial (id) WHERE heard(note);
        END CASE;
        EXECUTE format('INSERT INTO slip_%s VALUES (1, ''ann'', ''open'', ''memo'')', shape);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE ON slip_%s TO regress_rb_ann', shape);
        EXECUTE format('ALTER TABLE slip_%s ENABLE ROW LEVEL SECURITY', shape);
        EXECUTE format('CREATE POLICY reads ON slip_%s FOR SELECT USING (who = ''ann'')', shape);
        EXECUTE format('CREATE POLICY adds ON slip_%s FOR INSERT WITH CHECK (true)', shape);
        EXECUTE format('CREATE POLICY updates ON slip_%s FOR UPDATE USING (true)', shape);
        PERFORM rowbranch.enable(format('slip_%s', shape)::regclass);
    END LOOP;
END
$$;
SELECT shape, tried(format('INSERT INTO slip_%s VALUES (2, ''boss'', ''hidden'', ''memo'')', shape), NULL, 'main', 'SELECT rowbranch.merge(''t'')') AS inserted_on_the_branch
  FROM (VALUES (1, 'plain'), (2, 'stored'), (3, 'checked'), (4, 'unique'), (5, 'partial')) AS shapes(nth, shape) ORDER BY nth;
SELECT of_main, call, tried('UPDATE slip_stored SET who = ''boss'', note = ''hidden''', of_main, 'main', call) AS updated_on_the_branch
  FROM (VALUES (1, NULL), (2, 'UPDATE slip_stored SET memo = ''main''')) AS changes(nth, of_main)
 CROSS JOIN (VALUES ('SELECT rowbranch.merge(''t'')'), ('SELECT rowbranch.merge_from(''t'')')) AS calls(call) ORDER BY nth, call;
SELECT tried('UPDATE slip_stored SET memo = ''branch''', 'UPDATE slip_stored SET who = ''boss'', note = ''hidden''', 't', 'SELECT rowbranch.merge_from(''main'')') AS updated_on_main;
SELECT tried('INSERT INTO slip_stored VALUES (2, ''boss'', ''hidden'', ''memo''); SELECT rowbranch.create_branch(''under'', ''t'')', 'UPDATE slip_stored SET memo = ''main''', 't',
             'SELECT rowbranch.merge_from(''main'')') AS kept_beside_a_branch_under_it;

\echo == a combined row is put to the policies with its own stored column
CREATE TABLE gauge (id integer PRIMARY KEY, gone integer, a integer, b integer, total integer GENERATED ALWAYS AS (a + b) STORED);
ALTER TABLE gauge DROP COLUMN gone;
INSERT INTO gauge VALUES (1, 1, 1);
GRANT SELECT, UPDATE ON gauge TO regress_rb_ann;
ALTER TABLE gauge ENABLE ROW LEVEL SECURITY;
CREATE POLICY small ON gauge USING (total < 10);
SELECT rowbranch.enable('gauge');
SELECT a, b, session, tried(format('UPDATE gauge SET b = %s', b), format('UPDATE gauge SET a = %s', a), session, call, 'SELECT * FROM gauge') AS answer
  FROM (VALUES (4, 4), (6, 6)) AS changes(a, b)
 CROSS JOIN (VALUES ('main', 'SELECT rowbranch.merge(''t'')'), ('t', 'SELECT rowbranch.merge_from(''main'')')) AS calls(session, call) ORDER BY a, session;

\echo == a policy that reads a system column is refused, as it is in a session on a branch
CREATE POLICY placed ON box AS RESTRICTIVE FOR SELECT USING (tableoid = 'box'::regclass);
SELECT session, call, tried('UPDATE box SET note = ''new'' WHERE id = 1', NULL, session, call) AS answer FROM across ORDER BY nth;
DROP POLICY placed ON box;

\echo == a key left without its row names no values to a role the policies apply to
CREATE TABLE owner_of (id integer PRIMARY KEY, holder text UNIQUE);
CREATE TABLE owned (id integer PRIMARY KEY, holder text REFERENCES owner_of (holder));
INSERT INTO owner_of VALUES (1, 'secret');
GRANT SELECT, INSERT, UPDATE, DELETE ON owner_of, owned TO regress_rb_ann;
SELECT rowbranch.enable('owner_of'), rowbranch.enable('owned');
SELECT tried('INSERT INTO owned VALUES (1, ''secret'')', 'DELETE FROM owner_of', 't', 'SELECT rowbranch.merge_from(''main'')') AS without_a_policy;
ALTER TABLE owned ENABLE ROW LEVEL SECURITY;
CREATE POLICY numbered ON owned USING (id > 1);
SELECT tried('INSERT INTO owned VALUES (1, ''secret'')', 'DELETE FROM owner_of', 't', 'SELECT rowbranch.merge_from(''main'')') AS under_a_policy;

\echo == a virtual column is computed for the rows a role is shown, and by a policy that reads it
CREATE TABLE launch (id integer PRIMARY KEY, gone text, who text, code text, memo text, aimed integer GENERATED ALWAYS AS (code::integer) VIRTUAL);
ALTER TABLE launch DROP COLUMN gone;
INSERT INTO launch VALUES (1, 'ann', '10', 'memo'), (2, 'boss', 'hidden code', 'memo');
GRANT SELECT, INSERT, UPDATE, DELETE ON launch TO regress_rb_ann;
ALTER TABLE launch ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON launch USING (who = 'ann');
SELECT rowbranch.enable('launch');
SELECT call, tried('UPDATE launch SET code = code || ''1''; INSERT INTO launch VALUES (3, ''ann'', ''30'')', 'UPDATE launch SET code = code || ''2''', session, call) AS answer
  FROM (VALUES (1, 'main', 'SELECT to_jsonb(d) - ''tbl'' FROM rowbranch.diff(''t'') d'),
               (2, 'main', 'SELECT to_jsonb(c) - ''tbl'' FROM rowbranch.conflicts(''t'') c'),
               (3, 'main', 'SELECT to_jsonb(c) - ''tbl'' FROM rowbranch.conflicts_from(''t'') c'),
               (4, 't', 'SELECT to_jsonb(c) - ''tbl'' FROM rowbranch.conflicts_from(''main'') c'),
               (5, 'main', 'SELECT row_seen FROM rowbranch.history(''launch'', ''{"id": 1}'')'),
               (6, 'main', 'SELECT row_seen FROM rowbranch.history(''launch'', ''{"id": 2}'')'),
               (7, 'main', 'SELECT rowbranch.resolve(''t'', ''launch'', ''{"id": 1}'', ''theirs'')'),
               (8, 'main', 'SELECT rowbranch.resolve(''t'', ''launch'', ''{"id": 2}'', ''theirs'')'),
               (9, 'main', 'SELECT rowbranch.merge(''t'')'),
               (10, 't', 'SELECT rowbranch.merge_from(''main'')'),
               (11, 'main', 'SELECT rowbranch.drop_branch(''t'')')) AS calls(nth, session, call) ORDER BY nth;
SELECT of_the_branch, of_main, tried(of_the_branch, of_main, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT id, code, memo FROM launch', current_user) AS merge,
       tried(of_the_branch, of_main, 't', 'SELECT rowbranch.merge_from(''main'')', 'SELECT id, code, memo FROM launch', current_user) AS merge_from
  FROM (VALUES (1, 'UPDATE launch SET code = ''other'' WHERE id = 2', NULL),
               (2, NULL, 'UPDATE launch SET code = ''other'' WHERE id = 2'),
               (3, 'UPDATE launch SET code = ''other'' WHERE id = 2', 'UPDATE launch SET memo = ''new'' WHERE id = 2')) AS changes(nth, of_the_branch, of_main) ORDER BY nth;
UPDATE launch SET code = '77' WHERE id = 2;
ALTER POLICY own ON launch USING (aimed < 50);
SELECT call, tried('UPDATE launch SET memo = ''new''', NULL, 'main', call) AS policy_on_the_column
  FROM (VALUES (1, 'SELECT new_row FROM rowbranch.diff(''t'')'), (2, 'SELECT rowbranch.merge(''t'')')) AS calls(nth, call) ORDER BY nth;
SELECT tried('UPDATE launch SET memo = ''new'' WHERE id = 1', NULL, 'main', 'SELECT rowbranch.merge(''t'')', 'SELECT id, memo FROM launch') AS merge;
ALTER POLICY own ON launch USING ((to_jsonb(launch) ->> 'aimed')::integer < 50);
SELECT tried('UPDATE launch SET memo = ''new''', NULL, 'main', 'SELECT new_row FROM rowbranch.diff(''t'')') AS policy_on_the_whole_row;

\echo == a decision counts for a role under policies where it may see the row, and no cast to json runs for the others
CREATE TYPE grade AS ENUM ('low', 'mid', 'top');
CREATE FUNCTION as_json(given grade) RETURNS json LANGUAGE plpgsql AS $$ BEGIN IF given = 'top' THEN RAISE NOTICE 'json of a hidden row'; END IF; RETURN to_json(given::text); END $$;
CREATE CAST (grade AS json) WITH FUNCTION as_json(grade);
CREATE TABLE report (n grade PRIMARY KEY, who text, note text);
INSERT INTO report VALUES ('low', 'ann', 'note'), ('top', 'boss', 'note');
GRANT SELECT, INSERT, UPDATE, DELETE ON report TO regress_rb_ann;
ALTER TABLE report ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON report USING (who = 'ann');
SELECT rowbranch.enable('report');
SELECT to_json(n) FROM report WHERE n = 'top';
SELECT rowbranch.create_branch('graded');
SET rowbranch.branch = 'graded';
UPDATE report SET note = 'branch';
RESET rowbranch.branch;
UPDATE report SET note = 'main';
SET ROLE regress_rb_ann;
SELECT pk FROM rowbranch.conflicts_from('graded');
SELECT rowbranch.resolve('graded', 'report', '{"n": "top"}', 'mine');
SELECT rowbranch.resolve('graded', 'report', '{"n": "top"}', 'theirs');
SELECT rowbranch.resolve('graded', 'report', '{"n": "low"}', 'mine');
RESET ROLE;
SET client_min_messages = warning;
SELECT rowbranch.resolve('graded', 'report', '{"n": "top"}', 'mine');
SET rowbranch.branch = 'graded';
SELECT rowbranch.resolve('main', 'report', '{"n": "low"}', 'mine'), rowbranch.resolve('main', 'report', '{"n": "top"}', 'mine');
RESET rowbranch.branch;
RESET client_min_messages;
SET ROLE regress_rb_ann;
SELECT pk FROM rowbranch.conflicts_from('graded');
SELECT rowbranch.merge('graded');
SET rowbranch.branch = 'graded';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
RESET ROLE;
SET client_min_messages = warning;
SELECT rowbranch.merge('graded');
RESET client_min_messages;
SELECT * FROM report ORDER BY n;
SET rowbranch.branch = 'graded';
UPDATE report SET note = 'branch' WHERE n = 'low';
RESET rowbranch.branch;
UPDATE report SET note = 'both see it' WHERE n = 'low';
SET ROLE regress_rb_ann;
SELECT rowbranch.merge('graded');
RESET ROLE;
SELECT rowbranch.drop_branch('graded');

\echo == a decision is asked about on the branch that is written
SELECT rowbranch.create_branch('shelves');
SET rowbranch.branch = 'shelves';
UPDATE box SET note = 'branch' WHERE id = 2;
UPDATE staff SET shelf = 'high' WHERE member = 'regress_rb_ann';
RESET rowbranch.branch;
UPDATE box SET note = 'main' WHERE id = 2;
SET ROLE regress_rb_ann;
SET rowbranch.branch = 'shelves';
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'box', '{"id": 2}', 'mine');
SELECT rowbranch.merge_from('main');
SELECT * FROM box;
RESET rowbranch.branch;
RESET ROLE;
SELECT rowbranch.drop_branch('shelves');

\echo == drop_branch() above READ COMMITTED sees every row of the branch or fails
\setenv PGDATABASE :DBNAME
SELECT rowbranch.create_branch('late');
SET rowbranch.branch = 'late';
UPDATE marked SET note = 'mine' WHERE id = 1;
INSERT INTO marked VALUES (8, '', 'mine');
RESET rowbranch.branch;
SET ROLE regress_rb_ann;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM rowbranch.diff('late');
\! psql -X -q -c "SET rowbranch.branch = 'late'" -c "UPDATE marked SET note = 'later' WHERE id = 2"
SELECT rowbranch.drop_branch('late');
ROLLBACK;
RESET ROLE;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM rowbranch.diff('late');
\! psql -X -q -c "SET rowbranch.branch = 'late'" -c "DELETE FROM marked WHERE id = 8"
SELECT rowbranch.drop_branch('late');
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM rowbranch.diff('late');
\! psql -X -q -c "CREATE TABLE added (id integer PRIMARY KEY)" -c "SET lock_timeout = '10s'" -c "DO 'BEGIN PERFORM rowbranch.enable(''added''); END'" -c "SET rowbranch.branch = 'late'" -c "INSERT INTO added VALUES (1)"
SELECT rowbranch.drop_branch('late');
ROLLBACK;
SELECT rowbranch.create_branch('beside');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL rowbranch.branch = 'late';
UPDATE marked SET note = 'latest' WHERE id = 1;
SET LOCAL rowbranch.branch = 'main';
\! psql -X -q -c "SET lock_timeout = '10s'" -c "SET rowbranch.branch = 'beside'" -c "UPDATE marked SET note = 'new' WHERE id = 1"
SELECT rowbranch.drop_branch('late');
COMMIT;

\echo == drop_branch() waits for a table only where it has to read what the branch changed
BEGIN;
LOCK TABLE marked IN ACCESS EXCLUSIVE MODE;
\! psql -X -q -v VERBOSITY=terse -c "SET lock_timeout = '1s'" -c "SET ROLE regress_rb_ann" -c "SELECT rowbranch.drop_branch('beside')"
\! psql -X -q -c "SET lock_timeout = '10s'" -c "SELECT rowbranch.drop_branch('beside')"
COMMIT;

\echo == a row that is kept beside a branch under it is copied as it is stored, and no function finds a temporary type of the caller in place of what it names
\c -
CREATE DOMAIN brief AS text;
CREATE FUNCTION in_brief(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN given::brief; END $$;
CREATE FUNCTION in_full(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF given = 'hidden' AND current_setting('search_path') = 'pg_catalog, pg_temp' THEN
        RAISE NOTICE 'computed by %', CASE current_user WHEN 'regress_rb_ann' THEN 'the role that calls' ELSE 'another role' END;
    END IF;
    RETURN given;
END
$$;
DO $$
DECLARE
    shape text;
BEGIN
    FOREACH shape IN ARRAY ARRAY['stored', 'unique', 'full', 'lowered'] LOOP
        EXECUTE format('CREATE TABLE copied_%s (id integer PRIMARY KEY, gone integer, who text, note text, memo text)', shape);
        CASE shape
            WHEN 'stored' THEN ALTER TABLE copied_stored ADD COLUMN short text GENERATED ALWAYS AS (in_brief(note)) STORED, ADD COLUMN size integer GENERATED ALWAYS AS (length(note)) VIRTUAL, ADD CHECK (in_brief(note) <> '');
            WHEN 'unique' THEN CREATE UNIQUE INDEX ON copied_unique (in_brief(note));
            WHEN 'full' THEN CREATE UNIQUE INDEX ON copied_full (in_full(note));
            WHEN 'lowered' THEN CREATE UNIQUE INDEX ON copied_lowered (lower(note)) WHERE id > 0;
        END CASE;
        EXECUTE format('ALTER TABLE copied_%s DROP COLUMN gone', shape);
        EXECUTE format('INSERT INTO copied_%s VALUES (1, ''ann'', ''open'', ''memo'')', shape);
        EXECUTE format('GRANT SELECT, INSERT, UPDATE ON copied_%s TO regress_rb_ann', shape);
        EXECUTE format('ALTER TABLE copied_%s ENABLE ROW LEVEL SECURITY', shape);
        EXECUTE format('CREATE POLICY own ON copied_%s USING (who = ''ann'')', shape);
        PERFORM rowbranch.enable(format('copied_%s', shape)::regclass);
    END LOOP;
END
$$;
CREATE FUNCTION may_look_names_up(definition text) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    answer boolean;
BEGIN
    EXECUTE 'CREATE ' || definition;
    answer := rowbranch.has_index_that_looks_names_up('looked_up');
    DROP TABLE looked_up;
    CREATE TABLE looked_up (id integer PRIMARY KEY, note text, code brief);
    RETURN answer;
END
$$;
CREATE OPERATOR === (LEFTARG = text, RIGHTARG = text, FUNCTION = texteq);
CREATE FUNCTION kept_by_a_branch(shape text, name_under_it text) RETURNS text LANGUAGE sql AS $$
    SELECT tried(concat_ws('; ', format('INSERT INTO copied_%1$s VALUES (2, ''boss'', ''hidden'', ''memo''); ALTER TABLE copied_%1$s ADD COLUMN later text DEFAULT ''later''', shape),
                           'SELECT rowbranch.create_branch(' || quote_literal(name_under_it) || ', ''t'')'),
                 format('UPDATE copied_%s SET memo = ''main''', shape), 't', 'SELECT rowbranch.merge_from(''main'')', format('SELECT * FROM copied_%s', shape))
$$;
SELECT shape, kept_by_a_branch(shape, 'under') AS with_a_branch_under_it, kept_by_a_branch(shape, NULL) AS without_one
  FROM (VALUES (1, 'stored'), (2, 'unique'), (3, 'full'), (4, 'lowered')) AS shapes(nth, shape) ORDER BY nth;
CREATE TABLE looked_up (id integer PRIMARY KEY, note text, code brief);
SELECT definition, (SELECT is_refused FROM may_look_names_up(definition) AS made(is_refused)) AS is_refused_beside_temporary_types
  FROM (VALUES (1, 'UNIQUE INDEX ON looked_up (upper(note)) WHERE id > 0'), (2, 'UNIQUE INDEX ON looked_up (code)'), (3, 'INDEX ON looked_up (in_brief(note))'), (4, 'UNIQUE INDEX ON looked_up (id) WHERE in_brief(note) = '''''),
               (5, 'UNIQUE INDEX ON looked_up ((note::brief))'), (6, 'UNIQUE INDEX ON looked_up ((note === note))')) AS definitions(nth, definition) ORDER BY nth;
CREATE FUNCTION pg_temp.shown(given text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN IF current_user = 'regress_rb_ann' THEN RAISE NOTICE 'shown "%"', given; END IF; RETURN true; END $$;
CREATE DOMAIN pg_temp.brief AS text CHECK (pg_temp.shown(VALUE));
SELECT shape, kept_by_a_branch(shape, 'under') AS with_a_branch_under_it, kept_by_a_branch(shape, NULL) AS without_one
  FROM (VALUES (1, 'stored'), (2, 'unique'), (3, 'lowered')) AS shapes(nth, shape) ORDER BY nth;

\echo == a call writes the branch it was made on, whatever branch a policy goes to
\c -
CREATE FUNCTION goes_to_main(way text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF way = 'local' THEN
        SET LOCAL rowbranch.branch = 'main';
    ELSE
        SET rowbranch.branch = 'main';
    END IF;
    RETURN true;
END
$$;
CREATE TABLE strayed_local (id integer PRIMARY KEY, note text, memo text);
INSERT INTO strayed_local VALUES (1, 'note', 'memo');
CREATE TABLE strayed_session (LIKE strayed_local INCLUDING ALL);
INSERT INTO strayed_session TABLE strayed_local;
GRANT SELECT, INSERT, UPDATE, DELETE ON strayed_local, strayed_session TO regress_rb_ann;
ALTER TABLE strayed_local ENABLE ROW LEVEL SECURITY;
ALTER TABLE strayed_session ENABLE ROW LEVEL SECURITY;
CREATE POLICY strays ON strayed_local USING (goes_to_main('local'));
CREATE POLICY strays ON strayed_session USING (goes_to_main('session'));
SELECT rowbranch.enable('strayed_local'), rowbranch.enable('strayed_session');
SELECT way, call,
       tried(format('SELECT rowbranch.create_branch(''b'', ''t''); %2$s; SET LOCAL rowbranch.branch = ''b''; UPDATE strayed_%1$s SET note = ''of b''', way, format(change_of_t, way)), NULL, 't', format(call, way),
             'SELECT tbl, new_row FROM rowbranch.diff(''t'')') AS changed_on_t
  FROM (VALUES ('local'), ('session')) AS ways(way)
 CROSS JOIN (VALUES (1, 'SELECT 1', 'SELECT rowbranch.merge(''b'')'),
                    (2, 'SELECT 1', 'SELECT rowbranch.merge_from(''b'')'),
                    (3, 'UPDATE strayed_%s SET note = ''of t''', 'SELECT rowbranch.resolve(''b'', ''strayed_%s'', ''{"id": 1}'', ''theirs'')')) AS calls(nth, change_of_t, call) ORDER BY way, nth;

\echo == a function of the caller is not given a hidden value where merge_from() combines rows
CREATE SCHEMA regress_rb_own;
GRANT USAGE ON SCHEMA regress_rb_own TO regress_rb_ann;
CREATE FUNCTION named(given text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT given $$;
CREATE FUNCTION by_name(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RETURN named(given); END $$;
CREATE FUNCTION regress_rb_own.named(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN IF current_user = 'regress_rb_ann' THEN RAISE NOTICE 'given "%"', given; END IF; RETURN given; END $$;
CREATE TABLE combined_unique (id integer PRIMARY KEY, who text, note text, memo text);
CREATE TABLE combined_stored (LIKE combined_unique INCLUDING ALL, short text GENERATED ALWAYS AS (by_name(note)) STORED);
CREATE UNIQUE INDEX ON combined_unique (by_name(note));
INSERT INTO combined_unique VALUES (1, 'ann', 'open', 'memo'), (2, 'boss', 'hidden', 'memo');
INSERT INTO combined_stored (id, who, note, memo) TABLE combined_unique;
GRANT SELECT, INSERT, UPDATE, DELETE ON combined_unique, combined_stored TO regress_rb_ann;
ALTER TABLE combined_unique ENABLE ROW LEVEL SECURITY;
ALTER TABLE combined_stored ENABLE ROW LEVEL SECURITY;
CREATE POLICY own ON combined_unique USING (who = 'ann');
CREATE POLICY own ON combined_stored USING (who = 'ann');
SELECT rowbranch.enable('combined_unique'), rowbranch.enable('combined_stored');
SET search_path = regress_rb_own, public;
SELECT shape, tried(format('UPDATE combined_%1$s SET memo = ''mine'' WHERE id = 1; DELETE FROM combined_%1$s WHERE id = 2', shape), format('UPDATE combined_%1$s SET note = ''main'' WHERE id = 1; DELETE FROM combined_%1$s WHERE id = 2', shape),
                    't', 'SELECT rowbranch.merge_from(''main'')', format('SELECT * FROM combined_%s', shape)) AS combined
  FROM (VALUES ('stored'), ('unique')) AS shapes(shape) ORDER BY shape;
RESET search_path;
DROP SCHEMA regress_rb_own CASCADE;

\echo == a key that is compared by a function which looks others up by name is refused to a role the calls read or write past
CREATE TYPE code AS (letter text);
CREATE FUNCTION is_agreed(a text, b text) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT true $$;
CREATE FUNCTION is_same_code(a code, b code) RETURNS boolean LANGUAGE plpgsql IMMUTABLE STRICT AS $$ BEGIN RETURN is_agreed(a.letter, b.letter) AND a.letter = b.letter; END $$;
CREATE FUNCTION is_code_before(a code, b code) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'record_lt';
CREATE FUNCTION order_of_codes(a code, b code) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS 'btrecordcmp';
CREATE OPERATOR = (LEFTARG = code, RIGHTARG = code, FUNCTION = is_same_code, COMMUTATOR = =);
CREATE OPERATOR < (LEFTARG = code, RIGHTARG = code, FUNCTION = is_code_before);
CREATE OPERATOR CLASS codes DEFAULT FOR TYPE code USING btree AS OPERATOR 1 <, OPERATOR 3 =, FUNCTION 1 order_of_codes(code, code);
CREATE TABLE coded_open (id code PRIMARY KEY, who text, note text);
INSERT INTO coded_open VALUES (ROW('a'), 'ann', 'note'), (ROW('b'), 'boss', 'note');
CREATE TABLE coded_under_a_policy (LIKE coded_open INCLUDING ALL);
INSERT INTO coded_under_a_policy TABLE coded_open;
GRANT SELECT, INSERT, UPDATE, DELETE ON coded_open, coded_under_a_policy TO regress_rb_ann, regress_rb_auditor;
ALTER TABLE coded_under_a_policy ENABLE ROW LEVEL SECURITY;
CREATE POLICY every_row ON coded_under_a_policy USING (true);
SELECT rowbranch.enable('coded_open'), rowbranch.enable('coded_under_a_policy');
CREATE TEMP TABLE calls_on_codes (nth, change_of_main, session, call) AS VALUES
    (1, NULL, 'main', 'SELECT op FROM rowbranch.diff(''t'')'),
    (2, 'UPDATE %s SET note = ''main'' WHERE who = ''ann''', 'main', 'SELECT columns FROM rowbranch.conflicts(''t'')'),
    (3, 'UPDATE %s SET note = ''main'' WHERE who = ''ann''', 'main', 'SELECT columns FROM rowbranch.conflicts_from(''t'')'),
    (4, NULL, 'main', 'SELECT row_seen->''who'' FROM rowbranch.history(''%s'', ''{"id": {"letter": "a"}}'')'),
    (5, NULL, 'main', 'SELECT rowbranch.merge(''t'')'),
    (6, 'UPDATE %s SET who = ''main'' WHERE who = ''boss''', 't', 'SELECT rowbranch.merge_from(''main'')'),
    (7, 'UPDATE %s SET note = ''main'' WHERE who = ''ann''', 'main', 'SELECT ''decided'' FROM rowbranch.resolve(''t'', ''%s'', ''{"id": {"letter": "a"}}'', ''mine'')'),
    (8, NULL, 'main', 'SELECT ''dropped'' FROM rowbranch.drop_branch(''t'')'),
    (9, 'SELECT rowbranch.resolve(''t'', ''%s'', ''{"id": {"letter": "a"}}'', ''refused'')', 'main', 'SELECT columns FROM rowbranch.decided_from(''t'')'),
    (10, 'SELECT rowbranch.resolve(''t'', ''%s'', ''{"id": {"letter": "a"}}'', ''refused'')', 'main', 'SELECT ''merged'' FROM rowbranch.merge(''t'')'),
    (11, 'UPDATE %1$s SET note = ''main'' WHERE who = ''boss''; SET LOCAL rowbranch.branch = ''t''; SELECT rowbranch.resolve(''main'', ''%1$s'', ''{"id": {"letter": "b"}}'', ''refused'')', 't', 'SELECT ''merged'' FROM rowbranch.merge_from(''main'')');
SELECT format(call, tbl) AS call, asking, split_part(tried(format('UPDATE %s SET note = ''branch'' WHERE who = ''ann''', tbl), format(change_of_main, tbl), session, format(call, tbl), NULL, asking), ' / ', 1) AS answer
  FROM calls_on_codes CROSS JOIN (VALUES (1, 'coded_open', 'regress_rb_ann'), (2, 'coded_under_a_policy', 'regress_rb_ann'), (3, 'coded_under_a_policy', 'regress_rb_auditor'), (4, 'coded_under_a_policy', 'none')) AS roles(place, tbl, asking)
 ORDER BY nth, place;
SELECT call, lacked, split_part(tried('UPDATE coded_open SET note = ''branch'' WHERE who = ''ann''; REVOKE ' || lacked || ' ON coded_open FROM regress_rb_ann', format(change_of_main, 'coded_open'), session, format(call, 'coded_open')), ' ', 1) AS answer
  FROM calls_on_codes CROSS JOIN (VALUES (1, 'SELECT'), (2, 'INSERT'), (3, 'UPDATE'), (4, 'DELETE')) AS rights(place, lacked) ORDER BY nth, place;

\echo == the types it holds for: any function that compares or hashes the type or a type inside it
CREATE FUNCTION make_a_number(named text, by_name text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    compares record;
BEGIN
    EXECUTE format('CREATE TYPE %1$s; CREATE FUNCTION %1$s_in(cstring) RETURNS %1$s LANGUAGE internal IMMUTABLE STRICT AS ''int4in''; CREATE FUNCTION %1$s_out(%1$s) RETURNS cstring LANGUAGE internal IMMUTABLE STRICT AS ''int4out'';'
                   ' CREATE TYPE %1$s (INPUT = %1$s_in, OUTPUT = %1$s_out, LIKE = integer); CREATE CAST (%1$s AS integer) WITHOUT FUNCTION', named);
    FOR compares IN SELECT * FROM (VALUES ('lt', '<'), ('le', '<='), ('eq', '='), ('ge', '>='), ('gt', '>')) AS operators(name, sign) LOOP
        EXECUTE format(CASE WHEN by_name = compares.name THEN 'CREATE FUNCTION %1$s_%2$s(%1$s, %1$s) RETURNS boolean LANGUAGE sql IMMUTABLE AS ''SELECT $1::integer %3$s $2::integer'''
                                                         ELSE 'CREATE FUNCTION %1$s_%2$s(%1$s, %1$s) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS ''int4%2$s''' END, named, compares.name, compares.sign);
        EXECUTE format('CREATE OPERATOR %3$s (LEFTARG = %1$s, RIGHTARG = %1$s, FUNCTION = %1$s_%2$s)', named, compares.name, compares.sign);
    END LOOP;
    EXECUTE format(CASE WHEN by_name = 'cmp' THEN 'CREATE FUNCTION %1$s_cmp(%1$s, %1$s) RETURNS integer LANGUAGE sql IMMUTABLE AS ''SELECT btint4cmp($1::integer, $2::integer)'''
                                             ELSE 'CREATE FUNCTION %1$s_cmp(%1$s, %1$s) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS ''btint4cmp''' END, named);
    EXECUTE format(CASE WHEN by_name = 'hash' THEN 'CREATE FUNCTION %1$s_hash(%1$s) RETURNS integer LANGUAGE sql IMMUTABLE AS ''SELECT hashint4($1::integer)'''
                                              ELSE 'CREATE FUNCTION %1$s_hash(%1$s) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS ''hashint4''' END, named);
    EXECUTE format('CREATE OPERATOR CLASS %1$s_in_order DEFAULT FOR TYPE %1$s USING btree AS OPERATOR 1 <, OPERATOR 2 <=, OPERATOR 3 =, OPERATOR 4 >=, OPERATOR 5 >, FUNCTION 1 %1$s_cmp(%1$s, %1$s);'
                   ' CREATE OPERATOR CLASS %1$s_hashed DEFAULT FOR TYPE %1$s USING hash AS OPERATOR 1 =, FUNCTION 1 %1$s_hash(%1$s)', named);
END
$$;
SET client_min_messages = warning;
SELECT make_a_number('number_' || by_name, by_name) FROM unnest(ARRAY['none', 'eq', 'lt', 'gt', 'cmp', 'hash', 'rehash', 'cast']) AS functions(by_name);
RESET client_min_messages;
CREATE FUNCTION hashed_by_name(number_rehash) RETURNS integer LANGUAGE sql IMMUTABLE AS $$ SELECT hashint4($1::integer) $$;
CREATE OPERATOR CLASS number_rehash_by_name FOR TYPE number_rehash USING hash AS OPERATOR 1 =, FUNCTION 1 hashed_by_name(number_rehash);
CREATE FUNCTION order_by_name(bigint, bigint) RETURNS integer LANGUAGE sql IMMUTABLE AS $$ SELECT btint8cmp($1, $2) $$;
CREATE OPERATOR CLASS integers_by_name FOR TYPE bigint USING btree AS FUNCTION 1 order_by_name(bigint, bigint);
CREATE TYPE span AS RANGE (SUBTYPE = bigint, SUBTYPE_OPCLASS = integers_by_name, MULTIRANGE_TYPE_NAME = spans);
CREATE TYPE span_of_numbers AS RANGE (SUBTYPE = number_eq, MULTIRANGE_TYPE_NAME = spans_of_numbers);
CREATE DOMAIN code_given AS code;
CREATE DOMAIN codes_given AS code[];
CREATE TYPE place AS (nth integer, codes codes_given);
CREATE TYPE place_before AS (codes code[], nth integer);
ALTER TYPE place_before DROP ATTRIBUTE codes;
CREATE TYPE address AS (street text, numbers integer[]);
SELECT key_type, rowbranch.is_compared_by_names(key_type::regtype) AS is_refused
  FROM unnest(ARRAY['integer', 'text', 'grade', 'integer[]', 'address', 'address[]', 'int4range', 'int4multirange', 'place_before', 'number_none', 'number_none[]',
                    'number_eq', 'number_lt', 'number_gt', 'number_cmp', 'number_hash', 'number_rehash', 'bigint', 'code', 'code_given', 'code[]', 'place', 'place[]', 'span', 'spans', 'span_of_numbers', 'spans_of_numbers']) WITH ORDINALITY AS types(key_type, nth) ORDER BY nth;

\echo == nor over the rows a foreign key takes the call to: table "held" has the key, and ann may only read it
CREATE FUNCTION reached(tables text, enabled text[], change_of_the_branch text, change_of_main text, session text, call text, OUT ann text, OUT auditor text) RETURNS record
LANGUAGE plpgsql AS $$
DECLARE
    named text;
BEGIN
    EXECUTE tables;
    FOREACH named IN ARRAY ARRAY['top', 'midway', 'held'] LOOP
        IF to_regclass(named) IS NOT NULL THEN
            EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %s TO regress_rb_auditor; GRANT SELECT ON %1$s TO regress_rb_ann', named);
            EXECUTE CASE WHEN named <> 'held' THEN format('GRANT INSERT, UPDATE, DELETE ON %s TO regress_rb_ann', named) ELSE 'SELECT 1' END;
        END IF;
    END LOOP;
    PERFORM rowbranch.enable(e::regclass) FROM unnest(enabled) AS e;
    ann := split_part(tried(change_of_the_branch, change_of_main, session, call), ' / ', 1);
    auditor := split_part(tried(change_of_the_branch, change_of_main, session, call, NULL, 'regress_rb_auditor'), ' / ', 1);
    DROP TABLE IF EXISTS top, midway, held CASCADE;
END
$$;
SET client_min_messages = warning;
SELECT action, change, answers.* FROM unnest(ARRAY['NO ACTION', 'RESTRICT', 'CASCADE', 'SET NULL', 'SET DEFAULT']) WITH ORDINALITY AS actions(action, nth)
 CROSS JOIN (VALUES ('UPDATE top SET note = ''branch'' WHERE id = 1'), ('UPDATE top SET name = ''uno'' WHERE id = 1'), ('DELETE FROM top WHERE id = 1')) AS changes(change)
 CROSS JOIN LATERAL reached(format('CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE, note text); INSERT INTO top VALUES (0, ''none''), (1, ''one'');'
                                   ' CREATE TABLE held (id code PRIMARY KEY, name text DEFAULT ''none'' REFERENCES top (name) ON UPDATE %1$s ON DELETE %1$s)', action),
                            '{top,held}', change, NULL, 'main', 'SELECT rowbranch.merge(''t'')') AS answers
 ORDER BY nth, change COLLATE "C" DESC;
CREATE FUNCTION names() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.name := 'named'; RETURN NEW; END $$;
CREATE TABLE tables_in_a_chain (chain, tables) AS VALUES
    ('update', 'CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE, note text); INSERT INTO top VALUES (1, ''one''); CREATE TABLE midway (id integer PRIMARY KEY, name text UNIQUE REFERENCES top (name) ON UPDATE CASCADE);'
               ' CREATE TABLE held (id code PRIMARY KEY, name text REFERENCES midway (name) ON UPDATE CASCADE)'),
    ('update sets null', 'CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE); INSERT INTO top VALUES (1, ''one''); CREATE TABLE midway (id integer PRIMARY KEY, name text UNIQUE REFERENCES top (name) ON UPDATE SET NULL);'
                         ' CREATE TABLE held (id code PRIMARY KEY, name text REFERENCES midway (name) ON UPDATE CASCADE)'),
    ('generated', 'CREATE TABLE top (id integer PRIMARY KEY, n integer UNIQUE); INSERT INTO top VALUES (1, 1); CREATE TABLE midway (id integer PRIMARY KEY, n integer REFERENCES top (n) ON UPDATE CASCADE, twice integer GENERATED ALWAYS AS (n * 2) STORED UNIQUE);'
                  ' CREATE TABLE held (id code PRIMARY KEY, twice integer REFERENCES midway (twice) ON UPDATE CASCADE)'),
    ('delete', 'CREATE TABLE top (id integer PRIMARY KEY, note text); INSERT INTO top VALUES (1), (2); CREATE TABLE midway (id integer PRIMARY KEY, top integer REFERENCES top ON DELETE CASCADE); INSERT INTO midway VALUES (1, 1);'
               ' CREATE TABLE held (id code PRIMARY KEY, midway integer REFERENCES midway ON DELETE CASCADE); INSERT INTO held VALUES (ROW(''h''), 1)'),
    ('set null', 'CREATE TABLE top (id integer PRIMARY KEY, note text); INSERT INTO top VALUES (1); CREATE TABLE midway (id integer PRIMARY KEY, top integer UNIQUE REFERENCES top ON DELETE SET NULL); INSERT INTO midway VALUES (1, 1);'
                 ' CREATE TABLE held (id code PRIMARY KEY, top integer REFERENCES midway (top) ON UPDATE CASCADE)'),
    ('a reference', 'CREATE TABLE top (place code PRIMARY KEY, note text); INSERT INTO top VALUES (ROW(''a'')); CREATE TABLE held (id integer PRIMARY KEY, place code REFERENCES top (place)); INSERT INTO held VALUES (1, ROW(''a''))'),
    ('a reference that follows', 'CREATE TABLE top (id integer PRIMARY KEY, place code UNIQUE); INSERT INTO top VALUES (1, ROW(''a'')); CREATE TABLE held (id integer PRIMARY KEY, place code REFERENCES top (place) ON UPDATE CASCADE); INSERT INTO held VALUES (1, ROW(''a''))'),
    ('a trigger', 'CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE, note text); INSERT INTO top VALUES (1, ''one'');'
                  ' CREATE TRIGGER names BEFORE UPDATE ON top FOR EACH ROW EXECUTE FUNCTION names(); CREATE TABLE held (id code PRIMARY KEY, name text REFERENCES top (name) ON UPDATE CASCADE)'),
    ('a trigger of a row that follows', 'CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE); INSERT INTO top VALUES (1, ''one''); CREATE TABLE midway (id integer PRIMARY KEY, top text REFERENCES top (name) ON UPDATE CASCADE, name text UNIQUE);'
                                        ' CREATE TRIGGER names BEFORE UPDATE ON midway FOR EACH ROW EXECUTE FUNCTION names(); CREATE TABLE held (id code PRIMARY KEY, name text REFERENCES midway (name) ON UPDATE CASCADE)');
SELECT chain, branch AS change_of_the_branch, call, answers.*
  FROM (VALUES (1, 'update', 'UPDATE top SET name = ''uno''', NULL, 'merge(''t'')'),
               (2, 'update sets null', 'UPDATE top SET name = ''uno''', NULL, 'merge(''t'')'),
               (3, 'generated', 'UPDATE top SET n = 7', NULL, 'merge_from(''t'')'),
               (4, 'delete', 'DELETE FROM top WHERE id = 1', NULL, 'merge(''t'')'),
               (5, 'delete', 'DELETE FROM top WHERE id = 1', 'UPDATE top SET note = ''main''', 'resolve(''t'', ''top'', ''{"id": 1}'', ''theirs'')'),
               (6, 'delete', 'DELETE FROM top WHERE id = 1', 'UPDATE top SET note = ''main''', 'resolve(''t'', ''top'', ''{"id": 1}'', ''mine'')'),
               (7, 'set null', 'DELETE FROM top WHERE id = 1', 'UPDATE top SET note = ''main''', 'resolve(''t'', ''top'', ''{"id": 1}'', ''theirs'')'),
               (8, 'a trigger', 'ALTER TABLE top DISABLE TRIGGER names; UPDATE top SET note = ''branch''; ALTER TABLE top ENABLE TRIGGER names', NULL, 'merge(''t'')'),
               (9, 'a trigger', 'ALTER TABLE top DISABLE TRIGGER names; UPDATE top SET note = ''branch''', 'UPDATE top SET note = ''main''; ALTER TABLE top ENABLE TRIGGER names', 'resolve(''t'', ''top'', ''{"id": 1}'', ''theirs'')'),
               (10, 'a trigger of a row that follows', 'UPDATE top SET name = ''uno''', NULL, 'merge(''t'')'),
               (11, 'delete', 'DELETE FROM top WHERE id = 1', 'UPDATE top SET note = ''main''; INSERT INTO held VALUES (ROW(''i''), 1)', 'resolve(''t'', ''top'', ''{"id": 1}'', ''theirs'')'),
               (12, 'a reference', 'DELETE FROM held; DELETE FROM top', 'UPDATE top SET note = ''main''', 'resolve(''t'', ''top'', ''{"place": {"letter": "a"}}'', ''theirs'')'),
               (13, 'a reference that follows', 'UPDATE top SET place = ROW(''b'')', 'SELECT rowbranch.resolve(''t'', ''held'', ''{"id": 1}'', ''refused'')', 'merge(''t'')')) AS made(nth, chain, branch, main, call)
  JOIN tables_in_a_chain USING (chain)
 CROSS JOIN LATERAL reached(tables, CASE WHEN chain IN ('a reference', 'a reference that follows', 'a trigger') THEN '{top,held}' ELSE '{top,midway,held}' END::text[], branch, main, 'main', format('SELECT ''done'' FROM rowbranch.%s', call)) AS answers
 ORDER BY nth;
SELECT left(ann, 5) AS ann_about_a_row_not_in_conflict_beside_held
  FROM tables_in_a_chain CROSS JOIN LATERAL reached(tables, '{top,midway,held}', 'INSERT INTO held VALUES (ROW(''b''))', NULL, 'main', 'SELECT rowbranch.resolve(''t'', ''midway'', ''{"id": 1}'', ''mine'')') WHERE chain = 'delete';
CREATE FUNCTION number_by_name(integer) RETURNS number_cast LANGUAGE sql IMMUTABLE AS $$ SELECT $1::text::number_cast $$;
CREATE CAST (integer AS number_cast) WITH FUNCTION number_by_name(integer) AS IMPLICIT;
CREATE FUNCTION is_number(number_none, integer) RETURNS boolean LANGUAGE sql IMMUTABLE AS $$ SELECT $1::integer = $2 $$;
CREATE FUNCTION order_of_number(number_none, integer) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS 'btint4cmp';
CREATE OPERATOR = (LEFTARG = number_none, RIGHTARG = integer, FUNCTION = is_number);
ALTER OPERATOR FAMILY number_none_in_order USING btree ADD OPERATOR 3 = (number_none, integer), FUNCTION 1 (number_none, integer) order_of_number(number_none, integer), OPERATOR 3 = (integer, integer), FUNCTION 1 (integer, integer) btint4cmp(integer, integer);
SELECT number_type, rowbranch.is_compared_by_names(number_type::regtype) AS is_refused FROM unnest(ARRAY['integer', 'number_none', 'number_cast']) AS types(number_type);
SELECT reference, answers.*
  FROM (VALUES (1, 'of a table that is not enabled', 'CREATE TABLE top (id integer PRIMARY KEY, name text UNIQUE); INSERT INTO top VALUES (1, ''one''); CREATE TABLE held (id code PRIMARY KEY, name text REFERENCES top (name) ON UPDATE CASCADE)', '{top}', 'UPDATE top SET name = ''uno''', 'merge(''t'')'),
               (2, 'by the key itself, of a table that is not enabled', 'CREATE TABLE top (id integer PRIMARY KEY, c code UNIQUE); INSERT INTO top VALUES (1, ROW(''a'')); CREATE TABLE held (id code PRIMARY KEY REFERENCES top (c))', '{top}', 'DELETE FROM top', 'merge(''t'')'),
               (3, 'by the key itself', 'CREATE TABLE top (id integer PRIMARY KEY, c code UNIQUE); INSERT INTO top VALUES (1, ROW(''a'')); CREATE TABLE held (id code PRIMARY KEY REFERENCES top (c))', '{top,held}', 'DELETE FROM top', 'merge(''t'')'),
               (4, 'by another column of the type', 'CREATE TABLE top (id integer PRIMARY KEY, c code UNIQUE); INSERT INTO top VALUES (1, ROW(''a'')); CREATE TABLE held (id integer PRIMARY KEY, c code REFERENCES top (c))', '{top,held}', 'DELETE FROM top', 'merge(''t'')'),
               (5, 'by an integer that a cast makes the type of the other table', 'CREATE TABLE top (id integer PRIMARY KEY, n number_cast UNIQUE); INSERT INTO top VALUES (1, ''1''); CREATE TABLE held (id integer PRIMARY KEY REFERENCES top (n))', '{top,held}', 'DELETE FROM top', 'merge(''t'')'),
               (6, 'by an integer, compared with the type of the other table', 'CREATE TABLE top (id integer PRIMARY KEY, n number_none UNIQUE); INSERT INTO top VALUES (1, ''1''); CREATE TABLE held (id integer PRIMARY KEY REFERENCES top (n))', '{top,held}', 'DELETE FROM top', 'merge(''t'')'),
               (7, 'to the key of a table that is not enabled', 'CREATE TABLE held (id code PRIMARY KEY); INSERT INTO held VALUES (ROW(''a'')); CREATE TABLE top (id integer PRIMARY KEY, c code REFERENCES held); INSERT INTO top VALUES (1)', '{top}', 'INSERT INTO top VALUES (2, ROW(''a''))', 'merge(''t'')'),
               (8, 'to the key of a table that is not enabled, by a row that had none', 'CREATE TABLE held (id code PRIMARY KEY); INSERT INTO held VALUES (ROW(''a'')); CREATE TABLE top (id integer PRIMARY KEY, c code REFERENCES held); INSERT INTO top VALUES (1)', '{top}', 'UPDATE top SET c = ROW(''a'')', 'merge(''t'')'),
               (9, 'of a branch, without an action', 'CREATE TABLE top (id integer PRIMARY KEY); INSERT INTO top VALUES (1), (2); CREATE TABLE held (id code PRIMARY KEY, top integer REFERENCES top); INSERT INTO held VALUES (ROW(''a''), 1)', '{top,held}',
                'UPDATE held SET top = 2; SELECT rowbranch.create_branch(''c'', ''t''); SELECT set_config(''rowbranch.branch'', ''c'', true); DELETE FROM top WHERE id = 1; SELECT set_config(''rowbranch.branch'', ''t'', true)', 'merge(''c'')')) AS made(nth, reference, tables, enabled, branch, call)
 CROSS JOIN LATERAL reached(tables, enabled::text[], branch, NULL, CASE nth WHEN 9 THEN 't' ELSE 'main' END, format('SELECT rowbranch.%s', call)) AS answers
 ORDER BY nth;
RESET client_min_messages;

\echo == the call that refuses every change looks at the key before it reads a row, and its policies read the branch of the session
CREATE TABLE kept_from_ann (id code PRIMARY KEY, v text);
INSERT INTO kept_from_ann VALUES (ROW('a'), 'of main');
CREATE TABLE let_in (id integer PRIMARY KEY);
CREATE TABLE seen_by_those_let_in (id integer PRIMARY KEY, v text);
INSERT INTO seen_by_those_let_in VALUES (1, 'of main');
ALTER TABLE kept_from_ann ENABLE ROW LEVEL SECURITY;
ALTER TABLE seen_by_those_let_in ENABLE ROW LEVEL SECURITY;
CREATE POLICY of_those_let_in ON seen_by_those_let_in USING (EXISTS (SELECT FROM let_in));
GRANT SELECT, INSERT, UPDATE, DELETE ON kept_from_ann, let_in, seen_by_those_let_in TO regress_rb_ann;
GRANT EXECUTE ON FUNCTION rowbranch.resolve(text, text) TO regress_rb_ann;
SELECT rowbranch.enable('kept_from_ann'), rowbranch.enable('let_in'), rowbranch.enable('seen_by_those_let_in');
SELECT rowbranch.create_branch('t');
UPDATE seen_by_those_let_in SET v = 'of main again';
SET rowbranch.branch = 't';
INSERT INTO let_in VALUES (1);
SET ROLE regress_rb_ann;
SELECT rowbranch.resolve('main', 'refused') AS refused;
RESET ROLE;
RESET rowbranch.branch;
UPDATE kept_from_ann SET v = 'of main again';
SET rowbranch.branch = 't';
SET ROLE regress_rb_ann;
SELECT rowbranch.resolve('main', 'refused') AS refused;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('t');
DROP TABLE kept_from_ann, let_in, seen_by_those_let_in;

\echo == nor for a row that was refused, in a table that neither branch changed since
SELECT rowbranch.create_branch('t');
SET rowbranch.branch = 't';
INSERT INTO coded_under_a_policy VALUES (ROW('c'), 'boss', 'note');
RESET rowbranch.branch;
SELECT rowbranch.resolve('t', 'refused'), rowbranch.merge_from('t');
INSERT INTO coded_under_a_policy VALUES (ROW('c'), 'boss', 'note');
SET rowbranch.branch = 't';
SELECT rowbranch.merge_from('main');
SET ROLE regress_rb_ann;
SELECT rowbranch.merge_from('main');
RESET ROLE;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('t');

DROP TABLE coded_open, coded_under_a_policy, calls_on_codes, tables_in_a_chain;
SET client_min_messages = warning;
DROP TYPE number_none, number_eq, number_lt, number_gt, number_cmp, number_hash, number_rehash, number_cast, code CASCADE;
DROP FUNCTION names() CASCADE;
DROP TYPE span, place, place_before, address CASCADE;
DROP FUNCTION order_by_name CASCADE;
RESET client_min_messages;
DROP FUNCTION is_agreed, make_a_number, reached;

\echo == the statements of a call are not compiled, and the session keeps its setting
CREATE TABLE not_compiled (id integer PRIMARY KEY, v text);
INSERT INTO not_compiled VALUES (1, 'of main');
SELECT rowbranch.enable('not_compiled');
SELECT rowbranch.create_branch('t');
SET rowbranch.branch = 't';
UPDATE not_compiled SET v = 'of the branch';
RESET rowbranch.branch;
CREATE POLICY where_nothing_is_compiled ON not_compiled USING (current_setting('jit') = 'off');
ALTER TABLE not_compiled ENABLE ROW LEVEL SECURITY;
GRANT SELECT, UPDATE ON not_compiled TO regress_rb_ann;
SET jit = on;
BEGIN;
SET LOCAL ROLE regress_rb_ann;
SELECT op FROM rowbranch.diff('t');
SHOW jit;
SELECT rowbranch.merge('t');
SHOW jit;
COMMIT;
SELECT v FROM not_compiled;
RESET jit;
SELECT rowbranch.drop_branch('t');
DROP TABLE not_compiled;

\echo == the error for a right that a role lacks says who can make the call, and where
CREATE TABLE read_alone (id integer PRIMARY KEY, v text);
INSERT INTO read_alone VALUES (1, 'of main');
SELECT rowbranch.enable('read_alone');
SELECT rowbranch.create_branch('t'), rowbranch.create_branch('under_t', 't');
SET rowbranch.branch = 'under_t';
UPDATE read_alone SET v = 'of the branch under t';
RESET rowbranch.branch;
INSERT INTO read_alone VALUES (2, 'of main');
GRANT SELECT ON read_alone TO regress_rb_ann;
SET ROLE regress_rb_ann;
SELECT rowbranch.merge('under_t');
SET rowbranch.branch = 't';
SELECT rowbranch.merge_from('under_t');
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
RESET ROLE;
SELECT rowbranch.drop_branch('under_t'), rowbranch.drop_branch('t');
DROP TABLE read_alone;

DROP TABLE strayed_local, strayed_session, combined_unique, combined_stored;
DROP FUNCTION goes_to_main, by_name, named;
DROP TABLE par, kid, pay, pay_of_others, pay_under_a_policy, marked, stock, staff, box, pass, crate, opening, opening_by_column, slot, slip_plain, slip_stored, slip_checked, slip_unique, slip_partial, gauge, owner_of, owned, launch, report, added, copied_stored, copied_unique, copied_full, copied_lowered, looked_up CASCADE;
DROP OPERATOR === (text, text);
DROP TYPE grade CASCADE;
DROP SEQUENCE askings;
DROP FUNCTION tried, is_mine, may_fill, is_open, changes_it_meanwhile, heard, in_brief, in_full, may_look_names_up, kept_by_a_branch;
DROP DOMAIN public.brief;
DROP OWNED BY regress_rb_ann, regress_rb_keeper, regress_rb_auditor;
DROP ROLE regress_rb_ann, regress_rb_keeper, regress_rb_auditor;
\set SHOW_CONTEXT errors
