\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
CREATE ROLE regress_merging_one;
CREATE ROLE regress_merging_each;
CREATE ROLE regress_merging_columns;
RESET client_min_messages;
CREATE SCHEMA plain;
CREATE SCHEMA held;
CREATE FUNCTION public.say_merged() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '% % %: % -> %', TG_NAME, TG_WHEN, TG_OP, OLD, NEW;
    RETURN coalesce(NEW, OLD);
END
$$;
CREATE FUNCTION public.say_merged_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '%: %', TG_NAME, (SELECT string_agg(r::text, ' ' ORDER BY r.id) FROM written r);
    RETURN NULL;
END
$$;
SELECT format('SET search_path = %s, public;', s),
       'CREATE TABLE account (id integer PRIMARY KEY, email text UNIQUE, n integer DEFAULT 7, note text, must text NOT NULL DEFAULT ''set'')',
       'CREATE TABLE made (id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, amount integer, twice integer GENERATED ALWAYS AS (amount * 2) STORED, half integer GENERATED ALWAYS AS (amount / 2))',
       'INSERT INTO made (amount) VALUES (10), (20), (30)',
       'CREATE TABLE told (id integer PRIMARY KEY, n integer, note text, twice integer GENERATED ALWAYS AS (n * 2) STORED)',
       'INSERT INTO told VALUES (1, 1, ''one''), (2, 2, ''two''), (3, 3, ''three''), (4, 4, ''four'')',
       'CREATE TRIGGER stated_ahead BEFORE INSERT OR UPDATE OR DELETE ON told FOR EACH STATEMENT EXECUTE FUNCTION say_merged()',
       'CREATE TRIGGER stated_behind AFTER INSERT OR UPDATE OR DELETE ON told FOR EACH STATEMENT EXECUTE FUNCTION say_merged()',
       'CREATE TRIGGER of_n AFTER UPDATE OF n ON told FOR EACH ROW EXECUTE FUNCTION say_merged()',
       'CREATE TRIGGER of_twice AFTER UPDATE OF twice ON told FOR EACH STATEMENT EXECUTE FUNCTION say_merged()',
       'CREATE TRIGGER each_row AFTER INSERT OR UPDATE OR DELETE ON told FOR EACH ROW EXECUTE FUNCTION say_merged()',
       'CREATE TRIGGER rows_inserted AFTER INSERT ON told REFERENCING NEW TABLE AS written FOR EACH STATEMENT EXECUTE FUNCTION say_merged_rows()',
       'CREATE TRIGGER rows_updated AFTER UPDATE ON told REFERENCING NEW TABLE AS written FOR EACH STATEMENT EXECUTE FUNCTION say_merged_rows()',
       'CREATE TRIGGER rows_deleted AFTER DELETE ON told REFERENCING OLD TABLE AS written FOR EACH STATEMENT EXECUTE FUNCTION say_merged_rows()',
       'CREATE TABLE thinned (id integer PRIMARY KEY, gone text, n integer, cost numeric UNIQUE)',
       'ALTER TABLE thinned DROP COLUMN gone',
       'INSERT INTO thinned SELECT g, g * 10, g FROM generate_series(2, 6) g',
       'CREATE TABLE shared (id integer PRIMARY KEY, owner text, note text)',
       'INSERT INTO shared SELECT g, CASE WHEN g = 5 THEN ''other'' ELSE ''mine'' END, CASE WHEN g = 4 THEN ''locked'' ELSE ''n'' || g END FROM generate_series(1, 6) g',
       'ALTER TABLE shared ENABLE ROW LEVEL SECURITY',
       'CREATE POLICY of_every_command ON shared TO regress_merging_one USING (owner = ''mine'') WITH CHECK (note <> ''locked'')',
       'CREATE POLICY of_select ON shared FOR SELECT TO regress_merging_each USING (true)',
       'CREATE POLICY of_insert ON shared FOR INSERT TO regress_merging_each WITH CHECK (true)',
       'CREATE POLICY of_update ON shared FOR UPDATE TO regress_merging_each USING (owner = ''mine'') WITH CHECK (note <> ''locked'')',
       'CREATE POLICY of_delete ON shared FOR DELETE TO regress_merging_each USING (id <> 2)',
       'CREATE VIEW small AS SELECT * FROM account WHERE n < 100 WITH CHECK OPTION',
       'CREATE SEQUENCE turn',
       format('GRANT USAGE ON SCHEMA %s TO regress_merging_one, regress_merging_each, regress_merging_columns', s),
       'GRANT SELECT, INSERT, UPDATE, DELETE ON shared TO regress_merging_one, regress_merging_each',
       'GRANT SELECT (id, n), INSERT (id, n), UPDATE (n) ON account TO regress_merging_columns'
  FROM unnest(ARRAY['plain', 'held']) AS s \gexec
INSERT INTO held.account VALUES (1, 'a@x', 1), (2, 'b@x', 2), (3, 'c@x', 3), (4, 'd@x', 4);
INSERT INTO plain.account VALUES (1, 'a@x', 1), (2, 'b2@x', 20), (4, 'd@x', 4), (10, 'j@x', 10);
DELETE FROM plain.told WHERE id = 3;
DELETE FROM plain.made WHERE id = 3;
DELETE FROM plain.shared WHERE id = 3;
SET search_path = held, public;
SELECT count(rowbranch.enable(t)) FROM unnest(ARRAY['account', 'made', 'told', 'shared', 'thinned']::regclass[]) AS t;
SELECT rowbranch.create_branch('merging');
UPDATE account SET n = n + 1000 WHERE id = 4;
SET rowbranch.branch = 'merging';
UPDATE account SET email = 'b2@x', n = 20 WHERE id = 2;
DELETE FROM account WHERE id = 3;
INSERT INTO account VALUES (10, 'j@x', 10), (11, 'k@x', 11);
DELETE FROM account WHERE id = 11;
SET client_min_messages = warning;
DELETE FROM told WHERE id = 3;
RESET client_min_messages;
DELETE FROM made WHERE id = 3;
DELETE FROM shared WHERE id = 3;

CREATE FUNCTION answers_of(schema_name text, role_name text, stated text, left_in text) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    answers text[] := '{}';
    returned record;
    row_count bigint;
BEGIN
    PERFORM set_config('search_path', schema_name || ', public', true);
    BEGIN
        PERFORM set_config('role', role_name, true);
        FOR returned IN EXECUTE stated LOOP
            answers := answers || returned::text;
        END LOOP;
        GET DIAGNOSTICS row_count = ROW_COUNT;
        PERFORM set_config('role', 'none', true);
        SELECT coalesce(array_agg(a ORDER BY a COLLATE "C"), '{}') INTO answers FROM unnest(answers) a;
        FOR returned IN EXECUTE format('SELECT t.* FROM %s t ORDER BY id', left_in) LOOP
            answers := answers || format('left: %s', returned);
        END LOOP;
        RAISE SQLSTATE 'UNDO1';
    EXCEPTION WHEN SQLSTATE 'UNDO1' THEN
        NULL;
    WHEN OTHERS THEN
        answers := ARRAY[format('%s: %s', SQLSTATE, SQLERRM)];
    END;
    RETURN answers;
END
$$;
CREATE FUNCTION asked(stated text, left_in text DEFAULT 'account', role_name text DEFAULT 'none') RETURNS TABLE (on_the_branch text, on_a_plain_table text) LANGUAGE sql AS $$
    SELECT b.answer, CASE WHEN b.answer IS DISTINCT FROM p.answer THEN coalesce(p.answer, 'nothing') END
      FROM unnest(answers_of('held', role_name, stated, left_in)) WITH ORDINALITY AS b(answer, nth)
      FULL JOIN unnest(answers_of('plain', role_name, stated, left_in)) WITH ORDINALITY AS p(answer, nth) USING (nth)
     ORDER BY nth
$$;

SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1, 'a@x', 10), (2, 'b9@x', 20), (20, 'n@x', 30)) s(id, email, n) ON t.id = s.id
                      WHEN MATCHED THEN UPDATE SET n = t.n + s.n, email = s.email WHEN NOT MATCHED THEN INSERT (id, email, n) VALUES (s.id, s.email, s.n) RETURNING merge_action(), old.*, new.*$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (3, 'c9@x', 30), (11, 'k9@x', 40)) s(id, email, n) ON t.id = s.id
                      WHEN MATCHED THEN UPDATE SET n = -1 WHEN NOT MATCHED THEN INSERT (id, email, n) VALUES (s.id, s.email, s.n) RETURNING merge_action(), old.id, old IS NULL AS was_not_there, new.*$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1), (2), (4), (10), (30)) s(id) ON t.id = s.id
                      WHEN MATCHED AND t.id IN (1, 10) THEN DELETE WHEN MATCHED AND t.id = 2 THEN DO NOTHING WHEN MATCHED THEN UPDATE SET note = 'kept'
                      WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id) RETURNING merge_action(), old.id, new.id, new.note, t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1), (10), (3)) s(id) ON t.id = s.id
                      WHEN NOT MATCHED BY SOURCE AND t.n < 5 THEN DELETE WHEN NOT MATCHED BY SOURCE THEN UPDATE SET note = 'no source' WHEN NOT MATCHED THEN INSERT (id, note) VALUES (s.id, 'new') RETURNING merge_action(), old.id, new.*$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (77)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE AND t.id = 1 THEN DELETE WHEN NOT MATCHED BY SOURCE AND t.n = 4 THEN UPDATE SET note = 'four' RETURNING merge_action(), t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DELETE RETURNING merge_action(), old.id, new.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (40, 'a@x', 1), (41, 'q@x', 2)) s(id, email, n) ON t.email = s.email
                      WHEN MATCHED THEN UPDATE SET n = t.n + s.n WHEN NOT MATCHED THEN INSERT (id, email, n) VALUES (s.id, s.email, s.n) RETURNING merge_action(), new.id, new.n$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (4, 'q@x')) s(id, email) ON t.email = s.email WHEN NOT MATCHED THEN INSERT (id, email) VALUES (s.id, s.email) RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (10, 'q@x')) s(id, email) ON t.email = s.email WHEN NOT MATCHED THEN INSERT (id, email) VALUES (s.id, s.email) RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (50, 'a@x')) s(id, email) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, email) VALUES (s.id, s.email) RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (2, 'a@x')) s(id, email) ON t.id = s.id WHEN MATCHED THEN UPDATE SET email = s.email RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (4, 'j@x')) s(id, email) ON t.id = s.id WHEN MATCHED THEN UPDATE SET email = s.email RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1, 1), (1, 2)) s(id, n) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING account s ON t.id = s.id + 1 WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id, n) VALUES (100 + s.id, s.n)
                      WHEN NOT MATCHED BY SOURCE THEN UPDATE SET n = (SELECT count(*) FROM account a WHERE a.id > t.id) RETURNING merge_action(), t.id, t.n, s$$);
SELECT * FROM asked($$WITH merged AS (MERGE INTO account t USING (VALUES (1), (60)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id) RETURNING merge_action() AS action, t.id),
                           updated AS (UPDATE account SET note = 'beside' WHERE id = 2 RETURNING id)
                      SELECT action, m.id FROM merged m UNION ALL SELECT 'beside', id FROM updated$$);
SELECT * FROM asked($$WITH gone AS (DELETE FROM account WHERE id = 4 RETURNING *), fresh AS (INSERT INTO account (id, n) VALUES (61, 61) RETURNING *)
                      MERGE INTO account t USING (TABLE gone UNION ALL TABLE fresh) s ON t.id = s.id - 60 WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN DO NOTHING RETURNING merge_action(), t.id, t.n$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1), (2)) s(id) ON t.id = s.id AND random() >= 0 WHEN MATCHED THEN UPDATE SET note = 'drawn' RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (2), (10)) s(id) ON t.id = s.id WHEN MATCHED AND nextval('turn') <= 2 THEN UPDATE SET note = 'took a turn' RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE AND random() >= 0 THEN UPDATE SET note = 'drawn' RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET must = NULL RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET (n, note) = (SELECT a.n, a.email FROM account a WHERE a.id = 2) RETURNING t.*$$);
SELECT * FROM asked($$MERGE INTO small t USING (VALUES (1, 5), (62, 6)) s(id, n) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, s.n) RETURNING merge_action(), t.id, t.n$$);
SELECT * FROM asked($$MERGE INTO small t USING (VALUES (1, 500)) s(id, n) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1, 5), (62, 6)) s(id, n) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, s.n) RETURNING t.id, t.n$$, role_name => 'regress_merging_columns');
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.id$$, role_name => 'regress_merging_columns');
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED AND t.note IS NULL THEN UPDATE SET n = 0 RETURNING t.id$$, role_name => 'regress_merging_columns');
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET id = 99 RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1, 10), (4, 40)) s(id, n) ON t.id = s.id WHEN MATCHED THEN UPDATE SET id = s.id, n = s.n RETURNING t.id, t.n$$);

SELECT * FROM asked($$MERGE INTO made t USING (VALUES (1, 15), (2, 25)) s(id, amount) ON t.id = s.id
                      WHEN MATCHED AND s.id = 2 THEN DELETE WHEN MATCHED THEN UPDATE SET amount = s.amount RETURNING merge_action(), old.twice, old.half, new.*$$, 'made');
SELECT * FROM asked($$MERGE INTO made t USING (VALUES (3, 35), (1, 1)) s(id, amount) ON t.id = s.id WHEN MATCHED THEN UPDATE SET twice = DEFAULT
                      WHEN NOT MATCHED THEN INSERT (id, amount) OVERRIDING SYSTEM VALUE VALUES (s.id, s.amount) RETURNING merge_action(), t.*$$, 'made');
SELECT * FROM asked($$MERGE INTO made t USING (VALUES (79)) s(id) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, amount) VALUES (s.id, 9) RETURNING t.*$$, 'made');

SELECT * FROM asked($$MERGE INTO told t USING (VALUES (1, 10), (2, 20), (3, 30), (5, 50)) s(id, n) ON t.id = s.id
                      WHEN MATCHED AND t.id = 2 THEN DELETE WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, s.n) RETURNING merge_action(), t.*$$, 'told');
SELECT * FROM asked($$MERGE INTO told t USING (VALUES (1), (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'noted' WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 33) RETURNING merge_action(), t.*$$, 'told');
SELECT * FROM asked($$MERGE INTO told t USING (VALUES (3), (6)) s(id) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 33) RETURNING merge_action(), t.*$$, 'told');
SELECT * FROM asked($$MERGE INTO told t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING merge_action(), t.*$$, 'told');

SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (1), (3), (8)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'changed' WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'new') RETURNING merge_action(), t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (1), (2)) s(id) ON t.id = s.id WHEN MATCHED AND t.id = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET note = 'changed' RETURNING merge_action(), t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (4), (2)) s(id) ON t.id = s.id WHEN MATCHED AND t.id = 4 THEN DELETE WHEN MATCHED THEN UPDATE SET note = 'changed' RETURNING merge_action(), t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (5)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'seen' WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'new') RETURNING t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'locked' RETURNING t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (8)) s(id) ON t.id = s.id WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'locked') RETURNING t.*$$, 'shared', 'regress_merging_one');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (3), (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'changed' WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'locked') RETURNING merge_action(), t.*$$, 'shared', 'regress_merging_each');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (1), (3)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'locked' WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'new') RETURNING t.*$$, 'shared', 'regress_merging_each');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (3), (5)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (s.id, 'mine', 'locked') RETURNING merge_action(), t.*$$, 'shared', 'regress_merging_each');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (2)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE RETURNING t.*$$, 'shared', 'regress_merging_each');
SELECT * FROM asked($$MERGE INTO shared t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED AND t.id = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET note = 'changed' RETURNING t.*$$, 'shared', 'regress_merging_each');

SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1), (2), (30)) s(id) ON t.id = s.id WHEN MATCHED AND t.id = 1 THEN DELETE WHEN MATCHED THEN UPDATE SET n = 0 WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id)
                      RETURNING t.id, merge_action(), (SELECT merge_action()), (SELECT string_agg(a, ' ') FROM (SELECT x || (SELECT merge_action()) FROM unnest(ARRAY[merge_action(), 'and ']) x) q(a))$$);
RESET rowbranch.branch;
SELECT rowbranch.create_branch('beside_merging');
SET rowbranch.branch = 'beside_merging';
INSERT INTO account VALUES (12, 'l@x', 0);
SET rowbranch.branch = 'merging';
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE AND 20 / t.n > 1 THEN UPDATE SET note = 'over one' RETURNING t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1, 'a@x'), (2, 'new2@x'), (4, 'new4@x')) s(id, email) ON t.id = s.id AND t.email = s.email
                      WHEN NOT MATCHED BY SOURCE THEN DELETE WHEN NOT MATCHED THEN INSERT (id, email) VALUES (s.id + 1000, s.email) RETURNING merge_action(), t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (SELECT * FROM (VALUES (1, 1), (2, 2), (4, 3), (77, 4)) v(id, nth) ORDER BY nth) s ON t.id = s.id
                      WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id, email, n) VALUES (4, 'd@x', 77) RETURNING merge_action(), t.*$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (50, 'p@x'), (50, 'q@x')) s(id, email) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, email) VALUES (s.id, s.email) RETURNING t.id$$);
SET enable_hashjoin = off;
SET enable_mergejoin = off;
MERGE INTO account t USING (VALUES (1), (50), (1), (51)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0 WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id);
RESET enable_hashjoin;
RESET enable_mergejoin;
CREATE FUNCTION copied_by(stated text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    copied bigint;
BEGIN
    EXECUTE stated;
    EXECUTE format('SELECT count(*) FROM rowbranch_storage.layer_%s', 'account'::regclass::oid) INTO copied;
    RETURN copied;
END
$$;
BEGIN;
SELECT copied_by($$MERGE INTO account t USING (VALUES (77)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE$$) AS nothing_reached;
SELECT copied_by($$MERGE INTO account t USING (VALUES (77)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE AND t.n = 1 THEN UPDATE SET note = 'one'$$) AS one_reached;
SELECT copied_by($$MERGE INTO account t USING (VALUES (77)) s(id) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DO NOTHING$$) AS nothing_to_do;
SELECT rowbranch.create_branch('under_merging', 'merging');
SET LOCAL rowbranch.branch = 'under_merging';
MERGE INTO account t USING (VALUES (1), (2), (3), (4), (10)) s(id) ON t.id = s.id WHEN MATCHED AND t.id = 10 THEN DELETE WHEN MATCHED THEN UPDATE SET n = t.n + 1 WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 0) RETURNING merge_action(), t.*;
SELECT * FROM rowbranch.diff('under_merging') ORDER BY pk;
ROLLBACK;
CREATE FUNCTION probes_of(stated text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    line text;
    probes integer := 0;
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || stated LOOP
        probes := probes + (line ~ '^ *SubPlan')::integer;
    END LOOP;
    RETURN probes;
END
$$;
SELECT probes_of($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET email = 'n'$$)
     - probes_of($$MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET note = 'n'$$) AS probes_for_a_value;

SELECT * FROM asked($$MERGE INTO account t USING thinned s ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, s.n) RETURNING merge_action(), t.id, t.n, s$$);
SELECT * FROM asked($$MERGE INTO account t USING (VALUES (1), (2)) s(id) ON t.id = s.id AND EXISTS (SELECT FROM thinned o WHERE o.id = t.id) WHEN MATCHED THEN UPDATE SET n = 0 WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id + 50) RETURNING merge_action(), t.id$$);
SELECT * FROM asked($$MERGE INTO account t USING (thinned s LEFT JOIN thinned o ON o.id = s.id + 1) ON t.id = s.id WHEN NOT MATCHED BY SOURCE THEN DELETE WHEN MATCHED THEN UPDATE SET n = o.n RETURNING merge_action(), t.id, t.n$$);
EXPLAIN (COSTS OFF) MERGE INTO account t USING (SELECT * FROM (SELECT id, n FROM thinned UNION ALL SELECT id, n FROM thinned) u WHERE id = 2) s ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = s.n WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id) \g (format=unaligned tuples_only=on) | grep -c 'Filter: (u.id = 2)'
EXPLAIN (COSTS OFF) MERGE INTO account t USING (VALUES (1), (2)) s(id) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id) \g (format=unaligned tuples_only=on) | grep -c 'rb_own'
EXPLAIN (COSTS OFF) MERGE INTO account t USING (VALUES (1), (2)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = 0 \g (format=unaligned tuples_only=on) | grep -c 'Sort Key: .*CASE'
CREATE FUNCTION top_of_the_plan(stated text) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
    line text;
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || stated LOOP
        IF line ~ '^(Merge on|  Conflict)' THEN
            RETURN NEXT regexp_replace(line, '[0-9]+', 'N');
        END IF;
    END LOOP;
END
$$;
SELECT top_of_the_plan($$MERGE INTO account t USING (SELECT 77 AS id) s ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id) VALUES (s.id)$$) AS of_a_narrow_source;
SELECT top_of_the_plan($$MERGE INTO account t USING (VALUES (77, 'z@x', 1), (78, 'y@x', 2)) s(id, email, n) ON t.id = s.id WHEN NOT MATCHED THEN INSERT (id, email, n) VALUES (s.id, s.email, s.n)$$) AS of_a_wide_source;

PREPARE merged(integer) AS MERGE INTO account t USING (VALUES ($1)) s(id) ON t.id = s.id WHEN MATCHED THEN UPDATE SET n = t.n + 1 WHEN NOT MATCHED THEN INSERT (id, n) VALUES (s.id, 0);
SET plan_cache_mode = force_generic_plan;
EXECUTE merged(1);
EXECUTE merged(1);
EXECUTE merged(3);
RESET rowbranch.branch;
EXECUTE merged(1);
SET rowbranch.branch = 'merging';
SELECT id, n FROM account WHERE id IN (1, 3) ORDER BY id;
RESET plan_cache_mode;
RESET rowbranch.branch;
SELECT rowbranch.create_tag('merged_before');
SET rowbranch.branch = 'merged_before';
MERGE INTO account t USING (VALUES (1)) s(id) ON t.id = s.id WHEN MATCHED THEN DELETE;
RESET rowbranch.branch;
UPDATE account SET n = n - 1 WHERE id = 1;
SELECT rowbranch.merge('merging');
SELECT * FROM account ORDER BY id;

RESET search_path;
SELECT rowbranch.drop_branch('beside_merging'), rowbranch.drop_branch('merging'), rowbranch.drop_tag('merged_before');
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'held'::regnamespace);
SET client_min_messages = warning;
DROP SCHEMA plain, held CASCADE;
DROP FUNCTION say_merged(), say_merged_rows();
DROP ROLE regress_merging_one, regress_merging_each, regress_merging_columns;
RESET client_min_messages;
\set VERBOSITY default
