SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
DROP ROLE IF EXISTS regress_rb_owner, regress_rb_writer;
RESET client_min_messages;
CREATE ROLE regress_rb_owner;
CREATE ROLE regress_rb_writer;
CREATE SCHEMA met AUTHORIZATION regress_rb_owner;
GRANT USAGE ON SCHEMA met TO PUBLIC;
GRANT CREATE ON SCHEMA met TO regress_rb_writer;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_owner, regress_rb_writer;
SET ROLE regress_rb_owner;
SET search_path = met;
CREATE FUNCTION write_beside() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF pg_trigger_depth() = 1 AND NEW.n IN (1, 2) THEN
        BEGIN
            EXECUTE format('INSERT INTO met.%I VALUES (3, ''nested'', ''regress_rb_writer'', 4, 0) ON CONFLICT (u) DO NOTHING', TG_TABLE_NAME);
            IF NEW.n = 2 THEN
                RAISE EXCEPTION 'undone';
            END IF;
        EXCEPTION WHEN raise_exception THEN
            NULL;
        END;
    END IF;
    RETURN NEW;
END
$$;
CREATE FUNCTION make_people(name text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('CREATE TABLE met.%I (id integer PRIMARY KEY, email text, owner text, u integer UNIQUE, n integer DEFAULT 0)', name);
    EXECUTE format('CREATE UNIQUE INDEX ON met.%I (lower(email))', name);
    EXECUTE format('INSERT INTO met.%I SELECT g, ''Hidden '' || g, CASE WHEN g < 5 THEN ''nobody'' END, g FROM generate_series(1, 5) g', name);
    EXECUTE format('INSERT INTO met.%I VALUES (6, (SELECT string_agg(md5(g::text), '''') FROM generate_series(1, 80) g), ''nobody'', 6)', name);
    EXECUTE format('CREATE POLICY own_rows ON met.%I TO regress_rb_writer USING (owner = ''regress_rb_writer'')', name);
    EXECUTE format('ALTER TABLE met.%I ENABLE ROW LEVEL SECURITY', name);
    EXECUTE format('CREATE TRIGGER write_beside BEFORE INSERT ON met.%I FOR EACH ROW EXECUTE FUNCTION write_beside()', name);
    EXECUTE format('GRANT ALL ON met.%I TO regress_rb_writer', name);
END
$$;
SELECT make_people('plain'), make_people('people');
SELECT rowbranch.enable('people');
RESET ROLE;
SELECT rowbranch.create_branch('b');
CREATE FUNCTION rows_kept() RETURNS text LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    kept text;
BEGIN
    EXECUTE format('SELECT string_agg(id || CASE WHEN rb_dead THEN '' deleted'' ELSE '''' END, '', '' ORDER BY id) FROM %s', (SELECT layer FROM rowbranch.enabled WHERE relid = 'met.people'::regclass)) INTO kept;
    RETURN coalesce(kept, 'none');
END
$$;
CREATE FUNCTION layer_of_people() RETURNS regclass LANGUAGE sql SECURITY DEFINER AS $$ SELECT layer FROM rowbranch.enabled WHERE relid = 'met.people'::regclass $$;
CREATE FUNCTION returned_by(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    one record;
    returned text := '';
BEGIN
    FOR one IN EXECUTE statement LOOP
        returned := returned || one::text;
    END LOOP;
    RETURN coalesce(nullif(returned, ''), 'nothing');
END
$$;
CREATE FUNCTION answer(name text, statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    kept text;
BEGIN
    RAISE EXCEPTION USING ERRCODE = 'RBOK1', MESSAGE = met.returned_by(replace(statement, 'TABLE', name)), DETAIL = met.rows_kept();
EXCEPTION
    WHEN SQLSTATE 'RBOK1' THEN
        GET STACKED DIAGNOSTICS kept = PG_EXCEPTION_DETAIL;
        RETURN SQLERRM || CASE WHEN name = 'people' THEN ', kept ' || kept ELSE '' END;
    WHEN OTHERS THEN
        RETURN SQLSTATE || ' ' || replace(replace(SQLERRM, '"plain_', '"'), '"plain', '"people');
END
$$;

SET rowbranch.branch = 'b';
SET ROLE regress_rb_writer;
CREATE TEMP TABLE upserts AS
SELECT row_number() OVER () AS nr, statement FROM (VALUES
    ('INSERT INTO TABLE VALUES (60, ''a'', ''regress_rb_writer'', 60, 1), (61, ''hidden 3'', ''regress_rb_writer'', 61, 0), (62, ''hidden 2'', ''regress_rb_writer'', 62, 0) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (60, ''a'', ''regress_rb_writer'', 60, 2), (61, ''hidden 3'', ''regress_rb_writer'', 61, 0), (62, ''hidden 2'', ''regress_rb_writer'', 62, 0) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (61, ''hidden 3'', ''regress_rb_writer'', 61, 0), (62, ''hidden 2'', ''regress_rb_writer'', 62, 0), (60, ''a'', ''regress_rb_writer'', 60, 1) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (61, ''hidden 3'', ''regress_rb_writer'', 61, 0), (62, ''hidden 2'', ''regress_rb_writer'', 62, 0), (60, ''a'', ''regress_rb_writer'', 60, 2) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (3, ''new'', ''regress_rb_writer'', 63), (64, ''hidden 3'', ''regress_rb_writer'', 64), (65, ''newer'', ''regress_rb_writer'', 3) ON CONFLICT DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE SELECT 66, email, ''regress_rb_writer'', 66 FROM (SELECT string_agg(md5(g::text), '''') FROM generate_series(1, 80) g) AS long (email) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (6, ''new'', ''regress_rb_writer'', 66) ON CONFLICT (id) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE SELECT 66, email, ''regress_rb_writer'', 66 FROM (SELECT string_agg(md5(g::text), '''') FROM generate_series(1, 80) g) AS long (email) ON CONFLICT (lower(email)) DO UPDATE SET n = 5 RETURNING id'),
    ('WITH written AS (INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 67), (68, ''newer'', ''regress_rb_writer'', 68) ON CONFLICT (id) DO NOTHING RETURNING id) SELECT count(*) FROM written'),
    ('WITH written AS (INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 67) ON CONFLICT (id) DO NOTHING) SELECT 1'),
    ('WITH one AS (INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 67) ON CONFLICT (id) DO NOTHING RETURNING id), other AS (INSERT INTO TABLE VALUES (69, ''hidden 1'', ''regress_rb_writer'', 69) ON CONFLICT (lower(email)) DO NOTHING RETURNING id) SELECT (SELECT count(*) FROM one), (SELECT count(*) FROM other)'),
    ('INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 70) ON CONFLICT (u) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (1, ''hidden 1'', ''regress_rb_writer'', 70) ON CONFLICT (lower(email)) DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 2) ON CONFLICT (u) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 71) ON CONFLICT (u) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO TABLE VALUES (74, ''a'', ''regress_rb_writer'', 74), (74, ''b'', ''regress_rb_writer'', 75), (76, ''a'', ''regress_rb_writer'', 76) ON CONFLICT DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (74, ''a'', ''regress_rb_writer'', 74), (74, ''b'', ''regress_rb_writer'', 75) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO TABLE VALUES (5, ''new'', ''regress_rb_writer'', 72) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id')) AS v (statement);
SELECT nr, answer('plain', statement) AS on_a_plain_table, answer('people', statement) AS on_the_branch FROM upserts ORDER BY nr;
CREATE VIEW plain_seen AS SELECT * FROM plain;
CREATE VIEW people_seen AS SELECT * FROM people;
RESET ROLE;
SELECT answer('plain', statement) AS on_a_plain_table, answer('people', statement) AS on_the_branch
  FROM (VALUES
    ('INSERT INTO TABLE_seen VALUES (1, ''new'', ''regress_rb_writer'', 73) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO TABLE_seen VALUES (1, ''new'', ''regress_rb_writer'', 73) ON CONFLICT DO NOTHING RETURNING id'),
    ('INSERT INTO TABLE VALUES (1, ''new'', ''regress_rb_writer'', 73) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id, n')) AS v (statement);
SET ROLE regress_rb_writer;

BEGIN;
SAVEPOINT before_it;
INSERT INTO people VALUES (1, 'new', 'regress_rb_writer', 70) ON CONFLICT (id) DO NOTHING;
SELECT rows_kept();
ROLLBACK TO before_it;
SELECT rows_kept();
INSERT INTO people VALUES (1, 'new', 'regress_rb_writer', 70) ON CONFLICT (id) DO NOTHING;
COMMIT;
SELECT rows_kept();
INSERT INTO people VALUES (70, 'Hidden 1', 'regress_rb_writer', 70);
INSERT INTO people VALUES (70, 'new', 'regress_rb_writer', 1);
INSERT INTO people VALUES (70, 'new', 'regress_rb_writer', 70) RETURNING id;
DELETE FROM people;
RESET ROLE;
SELECT rowbranch.create_branch('c', 'b');
SET rowbranch.branch = 'c';
UPDATE people SET email = 'Hidden 2 on c' WHERE id = 2;
DELETE FROM people WHERE id = 3;
SELECT rows_kept();
SET ROLE regress_rb_writer;
INSERT INTO people VALUES (2, 'new', 'regress_rb_writer', 72), (73, 'hidden 2 ON C', 'regress_rb_writer', 73) ON CONFLICT DO NOTHING RETURNING id;
INSERT INTO people VALUES (2, 'new', 'regress_rb_writer', 72) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id;
BEGIN;
INSERT INTO people VALUES (3, 'new', 'regress_rb_writer', 3) ON CONFLICT (u) DO NOTHING RETURNING id;
ROLLBACK;
INSERT INTO people VALUES (3, 'Hidden 3', 'regress_rb_writer', 3) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id, n;
SELECT rows_kept();
RESET ROLE;
SET rowbranch.branch = 'b';

CREATE FUNCTION plan_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    line text;
    plan text := '';
BEGIN
    FOR line IN EXECUTE statement LOOP
        plan := plan || line;
    END LOOP;
    RETURN plan;
END
$$;
GRANT EXECUTE ON FUNCTION plan_of(text) TO PUBLIC;
SET ROLE regress_rb_writer;
SELECT plan_of('EXPLAIN (VERBOSE, COSTS OFF) INSERT INTO people VALUES (80, ''hidden 1'', ''regress_rb_writer'', 80) ON CONFLICT (lower(email)) DO UPDATE SET n = 5') ~ 'Hidden' AS names_a_hidden_value;
SELECT plan_of('EXPLAIN (ANALYZE, VERBOSE, COSTS OFF, TIMING OFF, SUMMARY OFF, BUFFERS OFF) INSERT INTO people VALUES (80, ''hidden 1'', ''regress_rb_writer'', 80) ON CONFLICT (lower(email)) DO NOTHING') ~ 'Hidden' AS names_a_hidden_value;
SELECT rows_kept();
\set VERBOSITY terse
SELECT rowbranch.key_is_in_the_way(layer_of_people(), ROW(1), false);
SELECT rowbranch.passes_the_policies(layer_of_people(), '(0,1)', 1);
INSERT INTO people VALUES (82, 'new', 'regress_rb_writer', 82) RETURNING rowbranch.passes_the_policies(layer_of_people(), '(0,1)', 1);
RESET ROLE;
CREATE FUNCTION ask_from_within() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.n = 9 THEN
        PERFORM rowbranch.key_is_in_the_way(met.layer_of_people(), ROW(1, false, NEW.*), false);
    ELSIF NEW.n = 10 THEN
        PERFORM rowbranch.passes_the_policies(met.layer_of_people(), '(0,1)', 1);
    END IF;
    RETURN NEW;
END
$$;
ALTER TABLE people DISABLE TRIGGER write_beside;
CREATE TRIGGER ask_from_within BEFORE INSERT ON people FOR EACH ROW EXECUTE FUNCTION ask_from_within();
SET ROLE regress_rb_writer;
INSERT INTO people VALUES (1, 'new', 'regress_rb_writer', 81, 9) ON CONFLICT (id) DO NOTHING;
INSERT INTO people VALUES (1, 'new', 'regress_rb_writer', 81, 10) ON CONFLICT (id) DO NOTHING;
RESET ROLE;
DROP TRIGGER ask_from_within ON people;

SET ROLE regress_rb_owner;
CREATE FUNCTION act_and_answer(name text) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
    act text := current_setting('met.act');
BEGIN
    IF act LIKE '%, once' THEN
        IF current_setting('met.is_asked') = 'yes' THEN
            RETURN true;
        END IF;
        PERFORM set_config('met.is_asked', 'yes', false);
    END IF;
    act := replace(act, 'read: ', '');
    IF act LIKE 'change%' THEN
        EXECUTE format('UPDATE met.%I SET body = body || '' changed'' WHERE id = 1', name);
    ELSIF act LIKE 'delete%' THEN
        EXECUTE format('DELETE FROM met.%I WHERE id = 1', name);
    ELSIF act LIKE 'lock%' THEN
        EXECUTE format('SELECT 1 FROM met.%I WHERE id = 1 FOR UPDATE', name);
    END IF;
    RETURN act LIKE '%shows%';
END
$$;
CREATE FUNCTION make_notes(name text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('CREATE TABLE met.%I (id integer PRIMARY KEY, body text, u integer UNIQUE)', name);
    EXECUTE format('INSERT INTO met.%I VALUES (1, ''one'', 1), (2, ''two'', 2), (3, ''three'', 3)', name);
    EXECUTE format('CREATE POLICY every_row ON met.%I FOR SELECT USING (CASE WHEN id = 1 AND current_setting(''met.act'') LIKE ''read: %%'' THEN met.act_and_answer(%L) ELSE true END)', name, name);
    EXECUTE format('CREATE POLICY every_new_row ON met.%I FOR INSERT WITH CHECK (true)', name);
    EXECUTE format('CREATE POLICY asks ON met.%I FOR UPDATE USING (CASE WHEN id = 1 AND current_setting(''met.act'') NOT LIKE ''read: %%'' THEN met.act_and_answer(%L) ELSE true END) WITH CHECK (true)', name, name);
    EXECUTE format('CREATE POLICY not_two ON met.%I AS RESTRICTIVE FOR UPDATE USING (id <> 2) WITH CHECK (true)', name);
    EXECUTE format('CREATE POLICY not_three ON met.%I AS RESTRICTIVE FOR UPDATE USING (id <> 3) WITH CHECK (true)', name);
    EXECUTE format('ALTER TABLE met.%I ENABLE ROW LEVEL SECURITY', name);
    EXECUTE format('GRANT ALL ON met.%I TO regress_rb_writer', name);
END
$$;
SELECT make_notes('plain_notes'), make_notes('notes');
SELECT rowbranch.enable('notes');
CREATE FUNCTION answer_to(name text, act text, statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    returned text;
BEGIN
    PERFORM set_config('met.act', act, false), set_config('met.is_asked', 'no', false);
    returned := met.returned_by(replace(statement, 'TABLE', name));
    PERFORM set_config('met.act', 'shows', false);
    RAISE EXCEPTION USING ERRCODE = 'RBOK1', MESSAGE = returned || ' and there is ' || met.returned_by(format('SELECT * FROM met.%I WHERE id = 1', name));
EXCEPTION
    WHEN SQLSTATE 'RBOK1' THEN
        RETURN SQLERRM;
    WHEN OTHERS THEN
        RETURN SQLSTATE || ' ' || replace(SQLERRM, 'plain_notes', 'notes');
END
$$;
SET ROLE regress_rb_writer;
SELECT act, target, answer_to('plain_notes', act, statement) AS on_a_plain_table, nullif(answer_to('notes', act, statement), answer_to('plain_notes', act, statement)) AS on_the_branch_instead
  FROM (VALUES
    ('id', 'INSERT INTO TABLE VALUES (1, ''new'', 9) ON CONFLICT (id) DO UPDATE SET body = ''met'' RETURNING id'),
    ('u', 'INSERT INTO TABLE VALUES (9, ''new'', 1) ON CONFLICT (u) DO UPDATE SET body = ''met'' RETURNING id'),
    ('id, does nothing', 'INSERT INTO TABLE VALUES (1, ''new'', 9) ON CONFLICT (id) DO NOTHING RETURNING id'),
    ('any, does nothing', 'INSERT INTO TABLE VALUES (9, ''new'', 1) ON CONFLICT DO NOTHING RETURNING id')) AS s (target, statement)
 CROSS JOIN (VALUES ('hides'), ('shows'), ('change, hides'), ('change, shows'), ('delete, hides'), ('delete, shows'), ('lock, hides'), ('lock, shows'), ('hides, once'), ('change, hides, once'), ('delete, hides, once'), ('read: delete, shows'), ('read: change, shows'), ('read: lock, shows'), ('read: hides')) AS a (act)
 ORDER BY target, act;
SELECT id, answer_to('plain_notes', 'hides', statement) AS on_a_plain_table, answer_to('notes', 'hides', statement) AS on_the_branch
  FROM generate_series(1, 3) id
 CROSS JOIN LATERAL (SELECT format('INSERT INTO TABLE VALUES (%s, ''new'', 9) ON CONFLICT (id) DO UPDATE SET body = ''met'' RETURNING id', id)) AS s (statement);
SELECT answer_to('plain_notes', act, statement) AS on_a_plain_table, answer_to('notes', act, statement) AS on_the_branch
  FROM (VALUES
    ('hides', 'WITH one AS (INSERT INTO TABLE VALUES (3, ''new'', 9) ON CONFLICT (id) DO NOTHING) INSERT INTO TABLE VALUES (3, ''new'', 9) ON CONFLICT (id) DO UPDATE SET body = ''met'' RETURNING id'),
    ('hides', 'WITH one AS (INSERT INTO TABLE VALUES (3, ''new'', 9) ON CONFLICT (id) DO UPDATE SET body = ''met'') INSERT INTO TABLE VALUES (3, ''new'', 9) ON CONFLICT (id) DO NOTHING RETURNING id'),
    ('delete, shows', 'INSERT INTO TABLE SELECT 1, ''new'', 9 WHERE met.act_and_answer(''TABLE'') ON CONFLICT (id) DO NOTHING RETURNING id')) AS s (act, statement);
RESET ROLE;

RESET rowbranch.branch;
SET ROLE regress_rb_owner;
CREATE FUNCTION make_papers(papers text, readers text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('CREATE TABLE met.%I (paper integer PRIMARY KEY)', readers);
    EXECUTE format('CREATE TABLE met.%I (id integer PRIMARY KEY, u integer UNIQUE, n integer DEFAULT 0)', papers);
    EXECUTE format('INSERT INTO met.%I VALUES (1, 1), (2, 2)', papers);
    EXECUTE format('CREATE POLICY every_paper ON met.%I FOR SELECT USING (true)', papers);
    EXECUTE format('CREATE POLICY every_new_paper ON met.%I FOR INSERT WITH CHECK (true)', papers);
    EXECUTE format('CREATE POLICY read_papers ON met.%I FOR UPDATE USING (EXISTS (SELECT FROM met.%I WHERE paper = id))', papers, readers);
    EXECUTE format('ALTER TABLE met.%I ENABLE ROW LEVEL SECURITY', papers);
    EXECUTE format('GRANT ALL ON met.%I, met.%I TO regress_rb_writer', papers, readers);
END
$$;
SELECT make_papers('plain_papers', 'plain_readers'), make_papers('papers', 'readers');
INSERT INTO plain_readers VALUES (1);
INSERT INTO readers VALUES (2);
SELECT rowbranch.enable('papers'), rowbranch.enable('readers');
RESET ROLE;
SET rowbranch.branch = 'b';
UPDATE readers SET paper = 1;
SET ROLE regress_rb_writer;
SELECT given, conflict, answer('plain_papers', statement) AS on_a_plain_table, answer('papers', statement) AS on_the_branch
  FROM (VALUES ('(1, 9)', 'id'), ('(9, 1)', 'u'), ('(2, 9)', 'id'), ('(9, 2)', 'u')) AS g (given, conflict)
 CROSS JOIN LATERAL (SELECT format('INSERT INTO TABLE VALUES %s ON CONFLICT (%s) DO UPDATE SET n = 5 RETURNING id, n', given, conflict)) AS s (statement);
RESET ROLE;

RESET rowbranch.branch;
SELECT rowbranch.drop_branch('c');
SELECT rowbranch.drop_branch('b');
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA met CASCADE;
DROP OWNED BY regress_rb_owner, regress_rb_writer;
DROP ROLE regress_rb_owner, regress_rb_writer;
RESET client_min_messages;
