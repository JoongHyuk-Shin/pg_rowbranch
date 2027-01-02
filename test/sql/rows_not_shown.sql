SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
DROP ROLE IF EXISTS regress_rb_owner, regress_rb_writer, regress_rb_stranger;
RESET client_min_messages;
CREATE ROLE regress_rb_owner;
CREATE ROLE regress_rb_writer;
CREATE ROLE regress_rb_stranger;
CREATE SCHEMA shown AUTHORIZATION regress_rb_owner;
CREATE SCHEMA plain AUTHORIZATION regress_rb_owner;
CREATE SCHEMA branched AUTHORIZATION regress_rb_owner;
GRANT USAGE ON SCHEMA shown, plain, branched TO PUBLIC;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_owner;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text) TO regress_rb_owner;
SET ROLE regress_rb_owner;
SET search_path = shown;
CREATE SEQUENCE hidden_values_given;
GRANT ALL ON SEQUENCE hidden_values_given TO PUBLIC;
CREATE FUNCTION noted(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF given LIKE 'Hidden%' THEN
        PERFORM nextval('shown.hidden_values_given');
    END IF;
    RETURN pg_catalog.lower(given);
END
$$;
CREATE FUNCTION make_accounts(place name) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', place || ', shown', true);
    CREATE TABLE accounts (
        id integer PRIMARY KEY,
        email text,
        owner text,
        n integer DEFAULT 0 CHECK (n < 1000),
        u integer UNIQUE,
        span int4range,
        noted text GENERATED ALWAYS AS (noted(email)) STORED,
        EXCLUDE USING gist (span WITH &&),
        CONSTRAINT not_enforced CHECK (n < 500) NOT ENFORCED
    );
    CREATE UNIQUE INDEX accounts_email ON accounts (noted(email));
    CREATE UNIQUE INDEX accounts_partial ON accounts (u, n) WHERE noted(email) LIKE '%n%';
    INSERT INTO accounts (id, email, owner, u, span)
    SELECT g, 'Hidden ' || g, 'nobody', 7 - g, int4range(g * 10, g * 10 + 5) FROM generate_series(1, 6) g
    UNION ALL
    SELECT g, 'Shown ' || g, 'regress_rb_writer', g, int4range(g * 10, g * 10 + 5) FROM generate_series(11, 13) g;
    ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;
    CREATE POLICY own_rows ON accounts TO regress_rb_writer USING (owner = (SELECT max(writer) FROM unnest(ARRAY['regress_rb_writer']) AS writer)) WITH CHECK (n <> 6);
    GRANT ALL ON accounts TO regress_rb_writer, regress_rb_stranger;
END
$$;
SELECT make_accounts('plain'), make_accounts('branched');
SELECT rowbranch.enable('branched.accounts');
CREATE FUNCTION change_every(statement text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', 'plain, shown', true);
    EXECUTE statement;
    PERFORM set_config('search_path', 'branched, shown', true);
    EXECUTE statement;
END
$$;
RESET ROLE;
SELECT rowbranch.create_branch('under');
SET rowbranch.branch = 'under';
SET ROLE regress_rb_owner;
SELECT change_every('UPDATE accounts SET email = email || '' under'' WHERE id = 4'), change_every('DELETE FROM accounts WHERE id = 6');
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('over', 'under');
SET rowbranch.branch = 'over';
SET ROLE regress_rb_owner;
SELECT change_every('UPDATE accounts SET email = email || '' over'' WHERE id IN (5, 12)');

CREATE FUNCTION rows_there() RETURNS text LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
    RETURN (SELECT string_agg(a::text, ' ' ORDER BY id) FROM accounts a);
END
$$;
CREATE FUNCTION answer(place name, statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    given_back text := '';
    row_back record;
BEGIN
    PERFORM set_config('search_path', place || ', shown', true);
    FOR row_back IN EXECUTE statement LOOP
        given_back := given_back || row_back::text;
    END LOOP;
    RAISE EXCEPTION USING ERRCODE = 'RBOK1', MESSAGE = given_back, DETAIL = rows_there();
EXCEPTION
    WHEN SQLSTATE 'RBOK1' THEN
        GET STACKED DIAGNOSTICS statement = PG_EXCEPTION_DETAIL;
        RETURN format('returned %s and left %s', coalesce(nullif(SQLERRM, ''), 'nothing'), md5(statement));
    WHEN OTHERS THEN
        RETURN SQLSTATE || ' ' || SQLERRM;
END
$$;
CREATE TABLE statements (nr integer GENERATED ALWAYS AS IDENTITY, statement text);
GRANT SELECT ON statements TO PUBLIC;
INSERT INTO statements (statement) VALUES
    ('UPDATE accounts SET n = 5 WHERE random() >= 0 RETURNING n'),
    ('UPDATE accounts SET email = ''moved'' WHERE random() >= 0 AND u = 12 RETURNING id'),
    ('DELETE FROM accounts WHERE random() >= 0 RETURNING owner'),
    ('MERGE INTO accounts a USING (VALUES (2), (4), (5), (11)) v (id) ON a.id = v.id AND random() >= 0 WHEN MATCHED THEN UPDATE SET n = 5 RETURNING a.n'),
    ('SELECT id FROM accounts WHERE random() >= 0 ORDER BY id FOR UPDATE'),
    ('SELECT id FROM accounts WHERE random() >= 0 ORDER BY id FOR SHARE'),
    ('UPDATE accounts SET id = 2, n = 6 WHERE id = 11 RETURNING id'),
    ('UPDATE accounts SET id = 2, n = 1000 WHERE id = 11 RETURNING id'),
    ('MERGE INTO accounts a USING (VALUES (2), (11)) v (id) ON a.id = v.id AND random() >= 0 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id, email) VALUES (v.id, ''new'') RETURNING a.id'),
    ('MERGE INTO accounts a USING (VALUES (2)) v (id) ON a.id = v.id WHEN NOT MATCHED THEN INSERT (id, owner, n) VALUES (v.id, ''regress_rb_writer'', 1000) RETURNING a.id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 6) RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 1000) RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 600) RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (60, ''regress_rb_writer'', 600) RETURNING id'),
    ('WITH taken AS (DELETE FROM accounts WHERE random() >= 0 RETURNING id) SELECT count(*) FROM taken'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 1000) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 1000) ON CONFLICT DO NOTHING RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 6) ON CONFLICT (id) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO accounts (id, owner, n) VALUES (2, ''regress_rb_writer'', 6) ON CONFLICT DO NOTHING RETURNING id'),
    ('INSERT INTO accounts (id, owner, u, n) VALUES (2, ''regress_rb_writer'', 11, 1000) ON CONFLICT (u) DO UPDATE SET n = 5 RETURNING id'),
    ('INSERT INTO accounts (id, owner, u, n) VALUES (60, ''regress_rb_writer'', 11, 1) ON CONFLICT (u) DO UPDATE SET n = 1000 RETURNING id');
INSERT INTO statements (statement)
SELECT format('INSERT INTO accounts (id, email, owner, u, span) VALUES %s%s RETURNING id, email', given, conflict)
  FROM (VALUES
    ('(2, ''new'', ''regress_rb_writer'', 50, NULL)'),
    ('(4, ''new'', ''regress_rb_writer'', 50, NULL)'),
    ('(5, ''new'', ''regress_rb_writer'', 50, NULL)'),
    ('(6, ''new'', ''regress_rb_writer'', 50, NULL)'),
    ('(12, ''new'', ''regress_rb_writer'', 50, NULL)'),
    ('(50, ''new'', ''regress_rb_writer'', 2, NULL)'),
    ('(50, ''HIDDEN 4 UNDER'', ''regress_rb_writer'', 50, NULL)'),
    ('(50, ''new'', ''regress_rb_writer'', 50, ''[12,13)''), (51, ''newer'', ''regress_rb_writer'', 51, NULL)'),
    ('(50, ''new'', ''regress_rb_writer'', 2, NULL), (51, ''newer'', ''regress_rb_writer'', 5, NULL), (52, ''newest'', ''regress_rb_writer'', 6, NULL)'),
    ('(2, ''new'', ''regress_rb_writer'', 11, NULL)'),
    ('(12, ''new'', ''regress_rb_writer'', 2, NULL)'),
    ('(50, ''new'', ''regress_rb_writer'', 50, NULL), (2, ''newer'', ''regress_rb_writer'', 51, NULL)')) AS g (given)
 CROSS JOIN (VALUES
    (''),
    (' ON CONFLICT DO NOTHING'),
    (' ON CONFLICT (id) DO NOTHING'),
    (' ON CONFLICT (u) DO NOTHING'),
    (' ON CONFLICT (noted(email)) DO NOTHING'),
    (' ON CONFLICT (id) DO UPDATE SET n = 5'),
    (' ON CONFLICT (u) DO UPDATE SET n = 5'),
    (' ON CONFLICT (noted(email)) DO UPDATE SET n = 5'),
    (' ON CONFLICT ON CONSTRAINT accounts_span_excl DO NOTHING')) AS c (conflict);

CREATE TABLE answers (setting text, nr integer, place text, answer text, hidden_values_given bigint);
GRANT ALL ON answers TO PUBLIC;
CREATE FUNCTION answer_every(setting text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    one record;
    given_before bigint;
    told text;
BEGIN
    FOR one IN SELECT s.nr, s.statement, p.place FROM shown.statements s CROSS JOIN (VALUES ('plain'), ('branched')) AS p (place) ORDER BY s.nr LOOP
        given_before := nextval('shown.hidden_values_given');
        told := shown.answer(one.place, one.statement);
        INSERT INTO shown.answers VALUES (setting, one.nr, one.place, told, nextval('shown.hidden_values_given') - given_before - 1);
    END LOOP;
END
$$;
SET ROLE regress_rb_writer;
SELECT answer_every('writer');
SET enable_indexscan = off;
SET enable_bitmapscan = off;
SELECT answer_every('writer, no index scans');
RESET enable_indexscan;
RESET enable_bitmapscan;
SET ROLE regress_rb_stranger;
SELECT answer_every('stranger');
SET ROLE regress_rb_owner;
SELECT answer_every('owner');
CREATE UNIQUE INDEX accounts_id ON plain.accounts (id);
CREATE UNIQUE INDEX accounts_id ON branched.accounts (id);
SET ROLE regress_rb_writer;
SELECT answer_every('writer, the key indexed twice');
SET ROLE regress_rb_owner;
SET search_path = shown;
CREATE VIEW beside AS
SELECT a.setting, a.nr, s.statement, p.answer AS on_a_plain_table, nullif(a.answer, p.answer) AS on_the_branch_instead,
       p.hidden_values_given AS given_plain, a.hidden_values_given AS given_branch
  FROM answers a
  JOIN answers p USING (setting, nr)
  JOIN statements s USING (nr)
 WHERE a.place = 'branched' AND p.place = 'plain';
SELECT setting, count(*) AS statements, count(*) FILTER (WHERE on_the_branch_instead IS NOT NULL) AS answered_otherwise,
       count(*) FILTER (WHERE on_a_plain_table ~ '^42501') AS refused_by_a_policy
  FROM beside GROUP BY setting ORDER BY min(nr), setting;
SELECT setting, statement, on_a_plain_table, on_the_branch_instead FROM beside WHERE on_the_branch_instead IS NOT NULL ORDER BY setting, nr;
SELECT statement, given_plain, given_branch FROM beside WHERE setting = 'writer' AND given_plain + given_branch > 0 ORDER BY nr;

CREATE FUNCTION given_by(statement text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    given_before bigint := nextval('shown.hidden_values_given');
BEGIN
    EXECUTE statement;
    RETURN nextval('shown.hidden_values_given') - given_before - 1;
END
$$;
CREATE FUNCTION let_through() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RETURN CASE TG_OP WHEN 'DELETE' THEN OLD ELSE NEW END;
END
$$;
CREATE FUNCTION times_a_part_runs(statement text) RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    line text;
    times integer := 0;
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF, BUFFERS OFF) ' || statement LOOP
        times := greatest(times, substring(line FROM 'loops=([0-9]+)')::integer);
    END LOOP;
    RETURN times;
END
$$;
SELECT times_a_part_runs('INSERT INTO branched.accounts (id) VALUES (5) ON CONFLICT (id) DO UPDATE SET n = 5');
CREATE TRIGGER let_through BEFORE UPDATE OR DELETE ON plain.accounts FOR EACH ROW EXECUTE FUNCTION let_through();
CREATE TRIGGER let_through BEFORE UPDATE OR DELETE ON branched.accounts FOR EACH ROW EXECUTE FUNCTION let_through();
SELECT given_by('DELETE FROM plain.accounts WHERE id = 5') AS on_a_plain_table, given_by('DELETE FROM branched.accounts WHERE id = 5') AS on_the_branch;
CREATE TABLE before_it AS SELECT * FROM branched.accounts;
SET ROLE regress_rb_writer;
SET search_path = shown;
\set VERBOSITY terse
INSERT INTO branched.accounts (id, email, owner) VALUES (2, 'new', 'regress_rb_writer') ON CONFLICT DO NOTHING;
UPDATE branched.accounts SET u = 5 WHERE id = 11;
SELECT given_by('TRUNCATE branched.accounts');
SET ROLE regress_rb_owner;
SET search_path = shown;
SELECT count(*) FROM branched.accounts;
SELECT op, count(*), count(*) FILTER (WHERE new_row IS NOT NULL) AS with_a_new_row FROM rowbranch.diff('over') GROUP BY op;
INSERT INTO branched.accounts (id, email, owner, u, span) SELECT id, email, owner, u, span FROM before_it;
SELECT count(*) FROM (TABLE branched.accounts EXCEPT TABLE before_it) AS changed;
TRUNCATE branched.accounts;
RESET rowbranch.branch;
RESET ROLE;
SELECT rowbranch.merge('over');
SELECT rowbranch.merge('under');
SELECT count(*) FROM branched.accounts;

SET ROLE regress_rb_owner;
CREATE FUNCTION make_bare(place name) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', place, true);
    CREATE TABLE bare (id integer PRIMARY KEY, n integer NOT NULL, part integer GENERATED ALWAYS AS (nullif(n, 0)) VIRTUAL NOT NULL);
    INSERT INTO bare VALUES (1, 1), (2, 2);
    CREATE POLICY small ON bare TO regress_rb_writer USING (id = (SELECT max(id) FROM pg_catalog.generate_series(1, 2) id)) WITH CHECK (n < 5 OR num_nulls(n) = 1);
    ALTER TABLE bare ENABLE ROW LEVEL SECURITY;
    GRANT ALL ON bare TO regress_rb_writer;
END
$$;
CREATE FUNCTION answer_of_bare(place name, statement text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', place, true);
    EXECUTE statement;
    RAISE EXCEPTION 'goes through';
EXCEPTION
    WHEN OTHERS THEN
        RETURN SQLERRM;
END
$$;
SELECT make_bare('plain'), make_bare('branched');
SELECT rowbranch.enable('branched.bare');
RESET ROLE;
SET rowbranch.branch = 'under';
SET ROLE regress_rb_writer;
SELECT statement, answer_of_bare('plain', statement) AS on_a_plain_table, answer_of_bare('branched', statement) AS on_the_branch
  FROM (VALUES
    ('INSERT INTO bare VALUES (1, 6)'),
    ('INSERT INTO bare VALUES (1, 4)'),
    ('INSERT INTO bare VALUES (1, NULL)'),
    ('INSERT INTO bare VALUES (1, 0)'),
    ('INSERT INTO bare VALUES (1, 6) ON CONFLICT DO NOTHING'),
    ('UPDATE bare SET id = 1, n = 6'),
    ('UPDATE bare SET id = 1, n = 4'),
    ('UPDATE bare SET id = 1, n = NULL'),
    ('UPDATE bare SET n = 4 WHERE random() >= 0'),
    ('MERGE INTO bare USING (VALUES (1)) v (id) ON bare.id = v.id WHEN NOT MATCHED THEN INSERT VALUES (v.id, 6)'),
    ('MERGE INTO bare USING (VALUES (1)) v (id) ON bare.id = v.id WHEN NOT MATCHED THEN INSERT VALUES (v.id, 4)')) AS v (statement);
RESET ROLE;
RESET rowbranch.branch;

SET ROLE regress_rb_owner;
CREATE TABLE branched.asked (id integer PRIMARY KEY, body text, place text UNIQUE NULLS NOT DISTINCT);
INSERT INTO branched.asked VALUES (1, 'hidden', 'here'), (2, 'hidden', NULL);
CREATE FUNCTION change_when_asked_again(row_id integer) RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
    IF current_setting('shown.is_asked', true) = 'yes' THEN
        UPDATE branched.asked SET body = 'changed by the policy' WHERE id = row_id;
        RETURN true;
    END IF;
    PERFORM set_config('shown.is_asked', 'yes', false);
    RETURN false;
END
$$;
ALTER TABLE branched.asked ENABLE ROW LEVEL SECURITY;
CREATE POLICY every_row ON branched.asked FOR SELECT USING (true);
CREATE POLICY new_rows ON branched.asked FOR INSERT WITH CHECK (true);
CREATE POLICY asks_twice ON branched.asked FOR UPDATE USING (CASE id WHEN 1 THEN change_when_asked_again(id) ELSE false END);
GRANT ALL ON branched.asked TO regress_rb_writer;
SELECT rowbranch.enable('branched.asked');
RESET ROLE;
SET rowbranch.branch = 'under';
SET ROLE regress_rb_writer;
INSERT INTO branched.asked VALUES (3, 'new', NULL) ON CONFLICT (place) DO UPDATE SET body = 'met';
INSERT INTO branched.asked VALUES (1, 'new', 'there') ON CONFLICT (id) DO UPDATE SET body = 'met' WHERE false;
SELECT * FROM branched.asked ORDER BY id;
RESET ROLE;
RESET rowbranch.branch;
SET ROLE regress_rb_owner;
CREATE FUNCTION make_areas(place name) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', place, true);
    CREATE TABLE areas (
        id integer PRIMARY KEY,
        area polygon,
        label text,
        owner text,
        EXCLUDE USING gist (area WITH &&),
        EXCLUDE USING hash (upper(label) WITH =)
    );
    INSERT INTO areas
    SELECT g, format('((%s,-90),(%s,-81),(%s,-81),(%s,-90),(%s,-90),(%s,-82),(%s,-82),(%s,-90))', g * 20, g * 20, g * 20 + 9, g * 20 + 9, g * 20 + 8, g * 20 + 8, g * 20 + 1, g * 20 + 1)::polygon,
           'a hidden label of area ' || g, 'nobody'
      FROM generate_series(1, 3) g;
    ALTER TABLE areas ENABLE ROW LEVEL SECURITY;
    CREATE POLICY own_rows ON areas TO regress_rb_writer USING (owner = 'regress_rb_writer');
    GRANT ALL ON areas TO regress_rb_writer;
END
$$;
SELECT make_areas('plain'), make_areas('branched');
CREATE FUNCTION areas_returned(place name, statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    one record;
    returned text := '';
BEGIN
    FOR one IN EXECUTE format(statement, place) LOOP
        returned := returned || one::text;
    END LOOP;
    RAISE EXCEPTION USING ERRCODE = 'RBOK1', MESSAGE = 'returned ' || coalesce(nullif(returned, ''), 'nothing');
EXCEPTION
    WHEN OTHERS THEN
        RETURN SQLERRM;
END
$$;
SELECT rowbranch.enable('branched.areas');
RESET ROLE;
SET rowbranch.branch = 'under';
SET ROLE regress_rb_writer;
SELECT given, areas_returned('plain', statement) AS on_a_plain_table, nullif(areas_returned('branched', statement), areas_returned('plain', statement)) AS on_the_branch_instead
  FROM (VALUES
    ('(50, ''((20,-86),(30,-86),(30,-85))'', ''new'', ''regress_rb_writer'')'),
    ('(50, ''((23,-89),(25,-89),(25,-87))'', ''new'', ''regress_rb_writer'')'),
    ('(50, NULL, ''A Hidden Label of Area 2'', ''regress_rb_writer'')'),
    ('(50, ''((23,-89),(25,-89),(25,-87))'', ''new'', ''regress_rb_writer''), (51, ''((60,-86),(70,-86),(70,-85))'', ''newer'', ''regress_rb_writer''), (52, NULL, ''A Hidden Label of Area 1'', ''regress_rb_writer''), (53, NULL, ''A Hidden Label of Area 3'', ''regress_rb_writer'')')) AS g (given)
 CROSS JOIN LATERAL (SELECT format('INSERT INTO %%I.areas VALUES %s ON CONFLICT DO NOTHING RETURNING id', given)) AS s (statement);
RESET ROLE;

RESET rowbranch.branch;
SELECT rowbranch.drop_branch('over');
SELECT rowbranch.drop_branch('under');
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA branched CASCADE;
DROP SCHEMA plain CASCADE;
DROP SCHEMA shown CASCADE;
DROP OWNED BY regress_rb_owner;
DROP ROLE regress_rb_owner, regress_rb_writer, regress_rb_stranger;
RESET client_min_messages;
