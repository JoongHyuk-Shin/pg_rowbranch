\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE SCHEMA plain;
CREATE SCHEMA held;
SELECT format('SET search_path = %s, public;', s),
       'CREATE TABLE account (id integer PRIMARY KEY, email text UNIQUE, name text, n integer, tag text, active boolean DEFAULT false, low text GENERATED ALWAYS AS (lower(name)) STORED)',
       'CREATE UNIQUE INDEX account_name ON account (upper(name))',
       'CREATE UNIQUE INDEX account_tag ON account (tag) WHERE active',
       'CREATE TABLE named (id integer PRIMARY KEY, name text, code integer, n integer DEFAULT 0, low text GENERATED ALWAYS AS (lower(name)) STORED UNIQUE, UNIQUE NULLS NOT DISTINCT (code))',
       'CREATE DOMAIN filled AS text NOT NULL',
       'CREATE TABLE strict (id integer PRIMARY KEY, code integer UNIQUE, note filled)',
       'INSERT INTO strict VALUES (1, 1, ''a'')',
       'CREATE UNIQUE INDEX named_id_again ON named (id)',
       'CREATE TABLE later (id integer PRIMARY KEY, a integer, b integer, span int4range, whole integer, CONSTRAINT later_a UNIQUE (a) DEFERRABLE, CONSTRAINT later_apart EXCLUDE USING gist (span WITH &&), UNIQUE (a, b))',
       'CREATE UNIQUE INDEX later_whole ON later ((later IS NULL), whole)',
       'INSERT INTO named VALUES (1, ''Ann'', 1), (2, ''Bob'', NULL)',
       'INSERT INTO later VALUES (1, 1, 1, ''[1,5)'', 1)'
  FROM unnest(ARRAY['plain', 'held']) AS s \gexec
INSERT INTO held.account VALUES (1, 'a@x', 'Ann', 1, 'red', true), (2, 'b@x', 'Bob', 2, 'blue', false), (3, 'c@x', 'Cy', 3, NULL, false), (4, 'd@x', 'Dee', 4, 'green', false);
INSERT INTO plain.account VALUES (1, 'a@x', 'Ann', 1, 'red', true), (2, 'b2@x', 'Bob', 20, 'blue', false), (4, 'd@x', 'Dee', 4, 'green', false), (10, 'j@x', 'Jo', 10, 'blue', true);
SET search_path = held, public;
SELECT rowbranch.enable('account'), rowbranch.enable('named'), rowbranch.enable('later'), rowbranch.enable('strict');
SELECT rowbranch.create_branch('upserting');
UPDATE account SET n = 1000 WHERE id = 4;
SET rowbranch.branch = 'upserting';
UPDATE account SET email = 'b2@x', n = 20 WHERE id = 2;
DELETE FROM account WHERE id = 3;
INSERT INTO account VALUES (10, 'j@x', 'Jo', 10, 'blue', true), (11, 'k@x', 'Kay', 11, NULL, false);
DELETE FROM account WHERE id = 11;

CREATE FUNCTION answers_of(schema_name text, statements text[]) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    answers text[] := '{}';
    returned record;
    stated text;
BEGIN
    PERFORM set_config('search_path', schema_name || ', public', true);
    BEGIN
        FOREACH stated IN ARRAY statements LOOP
            FOR returned IN EXECUTE stated LOOP
                answers := answers || returned::text;
            END LOOP;
        END LOOP;
        FOR returned IN SELECT a.* FROM account a ORDER BY id LOOP
            answers := answers || format('left: %s', returned);
        END LOOP;
        FOR returned IN SELECT n.* FROM named n ORDER BY id LOOP
            answers := answers || format('left: %s', returned);
        END LOOP;
        RAISE SQLSTATE 'UNDO1';
    EXCEPTION WHEN SQLSTATE 'UNDO1' THEN
        NULL;
    WHEN OTHERS THEN
        answers := answers || format('%s: %s', SQLSTATE, SQLERRM);
    END;
    RETURN answers;
END
$$;
CREATE FUNCTION asked(VARIADIC statements text[]) RETURNS TABLE (on_the_branch text, on_a_plain_table text) LANGUAGE sql AS $$
    SELECT b.answer, CASE WHEN b.answer IS DISTINCT FROM p.answer THEN coalesce(p.answer, 'nothing') END
      FROM unnest(answers_of('held', statements)) WITH ORDINALITY AS b(answer, nth)
      FULL JOIN unnest(answers_of('plain', statements)) WITH ORDINALITY AS p(answer, nth) USING (nth)
     WHERE b.answer NOT LIKE 'left: %' OR b.answer IS DISTINCT FROM p.answer
     ORDER BY nth
$$;

SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'New', 1) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n, tag = 'met ' || excluded.id RETURNING old.id, old.n, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'j@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (21, 'b2@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (22, 'b@x', 'Newer', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO strict (id) VALUES (2) ON CONFLICT (id) DO NOTHING RETURNING id$$);
SELECT * FROM asked($$INSERT INTO strict (id, code) VALUES (2, 1) ON CONFLICT (code) DO UPDATE SET note = 'b' RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (3, 'n@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (11, 'c@x', 'Newer', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (3, 'a@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (3, 'j@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (4, 'a@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$,
                    $$INSERT INTO account VALUES (10, 'd@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (4, 'n@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (10, 'n@x', 'New', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'JO', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'ANN', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x', 'New', 100), (21, 'b2@x', 'Newer', 100), (22, NULL, 'Null', 1), (23, NULL, 'Nil', 2)
                      ON CONFLICT (email) DO UPDATE SET n = account.n + excluded.n WHERE account.n > 1 AND excluded.n = 100 RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'New', 1), (21, 'n@x', 'Newer', 2) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x', 'New', 1) ON CONFLICT (email) DO UPDATE SET email = 'z@x' RETURNING *$$,
                    $$INSERT INTO account VALUES (21, 'a@x', 'Again', 1) ON CONFLICT (email) DO UPDATE SET email = 'd@x' RETURNING *$$,
                    $$INSERT INTO account VALUES (22, 'a@x', 'Once more', 1) ON CONFLICT (email) DO UPDATE SET email = 'd@x' RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x', 'New', 100), (3, 'q@x', 'Q', 5) ON CONFLICT ON CONSTRAINT account_email_key DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'ANN', 100), (21, 'm@x', 'Jo', 100), (22, 'k@x', 'Zed', 1) ON CONFLICT (upper(name)) DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'N1', 100, 'red', true), (21, 'm@x', 'N2', 100, 'blue', true), (22, 'k@x', 'N3', 100, 'red', false), (23, 'l@x', 'N4', 100, 'green', true)
                      ON CONFLICT (tag) WHERE active DO UPDATE SET n = account.n + excluded.n RETURNING old.id, new.*$$);
SELECT * FROM asked($$INSERT INTO account VALUES (1, 'n@x', 'N1', 100, 'red', false) ON CONFLICT (tag) WHERE active DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (1, 'n@x', 'ann', 100) ON CONFLICT (email) DO UPDATE SET n = 0 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x', 'N1'), (21, 'j@x', 'N2'), (22, 'n@x', 'N3'), (23, 'n@x', 'N4'), (3, 'c@x', 'N5'), (24, 'b@x', 'N6'), (25, NULL, 'N7') ON CONFLICT (email) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'n@x', 'N1', 1), (20, 'm@x', 'N2', 2) ON CONFLICT (email) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (30, 'e@x', 'E1'), (31, 'e@x', 'E2'), (30, 'f@x', 'E3'), (32, 'f@x', 'E4'), (33, 'a@x', 'E5'), (34, 'g@x', 'e4'), (35, 'h@x', 'E7'), (1, 'i@x', 'E8'), (3, 'c@x', 'Cy'), (36, 'l@x', 'JO')
                      ON CONFLICT DO NOTHING RETURNING *$$);
SELECT * FROM asked($$WITH met AS (INSERT INTO account SELECT 40 + g, CASE WHEN g % 2 = 0 THEN 's@x' ELSE 'a@x' END, 'S' || g, g FROM generate_series(1, 4) g ON CONFLICT DO NOTHING RETURNING id, n)
                      UPDATE account SET n = account.n + met.n FROM met, generate_series(1, 2) WHERE account.id = 4 RETURNING account.*$$);
SELECT * FROM asked($$WITH added AS (INSERT INTO account SELECT 40 + g, 'S' || g, 'S' || g, g FROM generate_series(1, 3) g ON CONFLICT DO NOTHING RETURNING id)
                      UPDATE account SET n = account.n + 1 FROM added WHERE account.id = 4 RETURNING account.*$$);
SELECT * FROM asked($$WITH changed AS (UPDATE account SET n = 9 WHERE id = 4 RETURNING id, email) INSERT INTO account VALUES (50, (SELECT email FROM changed), 'Late', 1) ON CONFLICT (email) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$WITH added AS (INSERT INTO account VALUES (51, 'z@x', 'Z', 1) RETURNING id) INSERT INTO account VALUES ((SELECT id FROM added), 'y@x', 'Y', 1) ON CONFLICT DO NOTHING RETURNING *$$);
SELECT * FROM asked($$WITH met AS (INSERT INTO named VALUES (10, 'ANN', 5), (11, 'Cy', 6), (12, 'cy', 7) ON CONFLICT (low) DO NOTHING RETURNING id),
                           known AS (INSERT INTO account VALUES (60, 'd@x', 'D', 1), (61, 'w@x', 'W', 1) ON CONFLICT (email) DO UPDATE SET n = account.n + 7 RETURNING id, n)
                      INSERT INTO named SELECT 20 + m.id + k.id, CASE WHEN k.id = 4 THEN 'bob' ELSE 'teal' END, k.id, k.n FROM met m, known k ON CONFLICT (low) DO UPDATE SET n = named.n + excluded.n RETURNING *$$);
SELECT * FROM asked($$INSERT INTO named VALUES (10, 'ANN', 10), (11, 'Cy', 11) ON CONFLICT (low) DO UPDATE SET n = named.n + 1, name = excluded.name RETURNING old.id, new.*$$,
                    $$INSERT INTO named VALUES (12, 'Dee', NULL), (13, 'Eve', 1) ON CONFLICT (code) DO UPDATE SET n = named.n + 10 RETURNING old.id, new.*$$,
                    $$INSERT INTO named VALUES (1, 'Fay', 14), (15, 'Gil', 15) ON CONFLICT (id) DO UPDATE SET n = named.n + 100 RETURNING old.id, new.*$$,
                    $$INSERT INTO named VALUES (16, 'BOB', 16) ON CONFLICT (id) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (1, 'n@x') ON CONFLICT (n) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (20, 'a@x') ON CONFLICT (email) DO UPDATE SET id = 21 RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (1, 'a9@x', 'Al', 5), (4, 'd9@x', 'Di', 6), (30, 'n@x', 'New', 30) ON CONFLICT (id)
                      DO UPDATE SET id = excluded.id, email = excluded.email, name = excluded.name, n = excluded.n RETURNING *$$,
                    $$INSERT INTO account VALUES (10, 'j@x') ON CONFLICT (email) DO UPDATE SET (id, n) = (SELECT excluded.id, 7) RETURNING *$$,
                    $$INSERT INTO account VALUES (1) ON CONFLICT (id) DO UPDATE SET id = NULL RETURNING *$$);
SELECT * FROM asked($$INSERT INTO later VALUES (2, 1, 2) ON CONFLICT (a) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO later VALUES (2, 2, 2, '[2,3)') ON CONFLICT ON CONSTRAINT later_apart DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO later VALUES (2, 2, 2, '[7,8)', 1) ON CONFLICT ((later IS NULL), whole) DO NOTHING RETURNING *$$);
SELECT * FROM asked($$INSERT INTO later VALUES (2, 1, 1, '[7,8)', 2) ON CONFLICT (a, b) DO UPDATE SET whole = 9 RETURNING *$$);

SELECT * FROM asked($$INSERT INTO account VALUES (70, 'r@x', 'R1', 1), (70, 's@x', 'R2', 2) RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (70, 'r@x', 'R1', 1), (71, 'r@x', 'R2', 2) RETURNING *$$);
SELECT * FROM asked($$WITH added AS (INSERT INTO account VALUES (70, 'r@x', 'R1', 1)) INSERT INTO account VALUES (70, 's@x', 'R2', 2) RETURNING *$$);
SELECT * FROM asked($$WITH gone AS (DELETE FROM account WHERE id IN (1, 4, 10) RETURNING *) INSERT INTO account SELECT id, email, name || ' again', n + 1 FROM gone ORDER BY id RETURNING *$$,
                    $$WITH changed AS (UPDATE account SET n = n + 1 WHERE id IN (1, 4, 10) RETURNING *) SELECT * FROM changed ORDER BY id$$);
SELECT * FROM asked($$WITH changed AS (UPDATE account SET n = 8 WHERE id = 2 RETURNING id) INSERT INTO account SELECT id, 'r@x', 'R1', 1 FROM changed RETURNING *$$);
SELECT * FROM asked($$INSERT INTO account VALUES (1, 'n1@x', 'N1', 100), (3, 'n3@x', 'N3', 300) ON CONFLICT (id) DO UPDATE SET (n, tag) = (SELECT excluded.n + o.n, o.email FROM account o WHERE o.id = account.id) RETURNING id, email, n, tag$$);
SELECT * FROM asked($$INSERT INTO account VALUES (3, 'n3@x', 'N3', 300) ON CONFLICT (id) DO UPDATE SET (n, tag) = (SELECT g, 'two rows' FROM generate_series(1, 2) g) RETURNING id, email, n, tag$$);
SELECT * FROM asked($$INSERT INTO account VALUES (3, 'n3@x', 'N3', 300) ON CONFLICT (id) DO UPDATE SET (n, tag) = (SELECT g, 'two rows for ' || excluded.id FROM generate_series(1, 2) g) RETURNING id, email, n, tag$$);
SELECT * FROM asked($$WITH met AS (INSERT INTO account VALUES (1, 'n1@x'), (2, 'n2@x'), (4, 'n4@x') ON CONFLICT (id) DO UPDATE SET (n, tag) = (SELECT (random() * 1000000000)::integer, 'drawn once') RETURNING n)
                      SELECT count(*), count(DISTINCT n) FROM met$$,
                    $$WITH cleared AS (UPDATE account SET n = 0 WHERE tag = 'drawn once' RETURNING id) SELECT count(*) FROM cleared$$);
COPY account (id, email, name) FROM stdin;
70	r@x	R1
70	s@x	R2
\.

SET plan_cache_mode = force_generic_plan;
PREPARE met(integer, text) AS INSERT INTO account VALUES ($1, $2, 'P' || $1, 1) ON CONFLICT (email) DO UPDATE SET n = account.n + 1 RETURNING *;
EXECUTE met(30, 'a@x');
EXECUTE met(31, 'p@x');
CREATE UNIQUE INDEX account_n ON account (n) WHERE n > 5000;
EXECUTE met(32, 'p@x');
DROP INDEX account_n;
EXECUTE met(33, 'p@x');
RESET rowbranch.branch;
EXECUTE met(34, 'm@x');
SET rowbranch.branch = 'upserting';
DEALLOCATE met;
RESET plan_cache_mode;
CREATE FUNCTION scans_of_the_layer(stated text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    line text;
    scans integer := 0;
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || stated LOOP
        scans := scans + (line ~ 'Scan.* on layer_[0-9]+( |$)|rowbranch\.is_inherited\(.*\.layer_')::integer;
    END LOOP;
    RETURN scans;
END
$$;
SELECT scans_of_the_layer($$INSERT INTO account VALUES (20, 'a@x') ON CONFLICT (id) DO NOTHING$$) AS by_the_key,
       scans_of_the_layer($$INSERT INTO account VALUES (20, 'a@x') ON CONFLICT (email) DO NOTHING$$) AS by_a_value;
CREATE FUNCTION cost_of(stated text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
    plan json;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT JSON) ' || stated INTO plan;
    RETURN plan->0->'Plan'->>'Total Cost';
END
$$;
CREATE TABLE just_enabled (LIKE account INCLUDING ALL);
SELECT rowbranch.enable('just_enabled');
SELECT cost_of($$INSERT INTO just_enabled VALUES (20, 'a@x') ON CONFLICT (email) DO NOTHING$$) < current_setting('jit_above_cost')::numeric AS runs_without_compiling;
CREATE TABLE changed_since (id integer PRIMARY KEY, code integer UNIQUE);
INSERT INTO changed_since SELECT n, n FROM generate_series(1, 5000) AS n;
SELECT rowbranch.enable('changed_since');
RESET rowbranch.branch;
UPDATE changed_since SET code = code;
SET rowbranch.branch = 'upserting';
EXPLAIN (COSTS OFF) INSERT INTO changed_since VALUES (5001, 7) ON CONFLICT (code) DO NOTHING \g (format=unaligned tuples_only=on) | grep -c 'Seq Scan on hist_'
BEGIN;
UPDATE changed_since SET code = -code;
ROLLBACK;
DO $$ BEGIN EXECUTE format('ANALYZE rowbranch_storage.layer_%s', 'changed_since'::regclass::oid); END $$;
SELECT relpages > 10 AS has_pages, reltuples AS rows_left FROM pg_class WHERE relname = format('layer_%s', 'changed_since'::regclass::oid);
EXPLAIN (COSTS OFF) INSERT INTO changed_since SELECT n, n FROM generate_series(1, 5000) AS n ON CONFLICT (code) DO UPDATE SET code = excluded.code \g (format=unaligned tuples_only=on) | grep -c 'Index Cond: (rb_layer = [0-9]*)$'

CREATE FUNCTION say_low() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE WARNING '% of %', TG_NAME, NEW.id; RETURN NULL; END $$;
CREATE TRIGGER of_low AFTER UPDATE OF low ON named FOR EACH ROW EXECUTE FUNCTION say_low();
CREATE TRIGGER of_name AFTER UPDATE OF name ON named FOR EACH ROW EXECUTE FUNCTION say_low();
DELETE FROM named WHERE id = 1;
INSERT INTO named VALUES (1, 'Zoe', 7), (2, 'Bob', 8) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING *;
INSERT INTO named VALUES (2, 'Bo', 8) ON CONFLICT (id) DO UPDATE SET name = excluded.name RETURNING *;
DROP TRIGGER of_low ON named;
DROP TRIGGER of_name ON named;

SELECT rowbranch.create_branch('under_upserting', 'upserting');
SET rowbranch.branch = 'under_upserting';
INSERT INTO account VALUES (50, 'j@x', 'J1'), (51, 'a@x', 'A1'), (52, 'z@x', 'Z1'), (2, 'b2@x', 'B1') ON CONFLICT (email) DO UPDATE SET n = -1 RETURNING old.id, new.id, new.n;
RESET rowbranch.branch;
SELECT rowbranch.merge('under_upserting');
SELECT rowbranch.merge('upserting');
SELECT id, email, n FROM account ORDER BY id;

CREATE TABLE sealed (id int PRIMARY KEY, code text UNIQUE, note text, secret text);
CREATE FUNCTION seal() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.secret := 'only the owner reads this'; RETURN NEW; END $$;
CREATE TRIGGER seal BEFORE INSERT ON sealed FOR EACH ROW EXECUTE FUNCTION seal();
INSERT INTO sealed VALUES (1, 'one', 'first');
SELECT rowbranch.enable('sealed');
CREATE ROLE regress_rb_giver;
GRANT USAGE ON SCHEMA rowbranch, held TO regress_rb_giver;
GRANT INSERT, UPDATE (note), SELECT (id, code, note) ON sealed TO regress_rb_giver;
SET ROLE regress_rb_giver;
SET rowbranch.branch = 'upserting';
INSERT INTO sealed (id, code) VALUES (1, 'one') ON CONFLICT (id) DO UPDATE SET note = excluded.secret RETURNING note;
INSERT INTO sealed (id, code) VALUES (1, 'one') ON CONFLICT (code) DO UPDATE SET note = 'x' WHERE excluded.secret > 'a' RETURNING note;
INSERT INTO sealed (id, code) VALUES (1, 'one') ON CONFLICT (id) DO UPDATE SET note = excluded.code RETURNING note;
RESET ROLE;
INSERT INTO sealed (id, code) VALUES (1, 'one') ON CONFLICT (id) DO UPDATE SET note = excluded.secret RETURNING note;
RESET rowbranch.branch;

\echo == a value that two unique indexes refuse names the one made first
CREATE TABLE pairs (id int PRIMARY KEY, a int UNIQUE, b int, UNIQUE (a, b));
ALTER TABLE pairs CLUSTER ON pairs_a_key;
BEGIN;
SET LOCAL enable_hashjoin = off;
SET LOCAL enable_mergejoin = off;
SET LOCAL enable_indexscan = off;
SET LOCAL enable_bitmapscan = off;
SELECT rowbranch.enable('pairs');
COMMIT;
SET rowbranch.branch = 'upserting';
INSERT INTO pairs VALUES (1, 1, 1);
INSERT INTO pairs VALUES (2, 1, 1);
RESET rowbranch.branch;

RESET search_path;
SELECT rowbranch.drop_branch('under_upserting'), rowbranch.drop_branch('upserting');
SELECT rowbranch.disable('held.pairs'), rowbranch.disable('held.sealed'), rowbranch.disable('held.account'), rowbranch.disable('held.named'), rowbranch.disable('held.later'), rowbranch.disable('held.strict');
SET client_min_messages = warning;
DROP TRIGGER seal ON held.sealed;
DROP FUNCTION held.seal, held.say_low, held.answers_of, held.asked, held.scans_of_the_layer, held.cost_of;
REVOKE ALL ON SCHEMA rowbranch FROM regress_rb_giver;
DROP SCHEMA plain, held CASCADE;
DROP ROLE regress_rb_giver;
RESET client_min_messages;
\set VERBOSITY default
