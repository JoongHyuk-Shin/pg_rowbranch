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
        EXCLUDE USING gist (span WITH &&)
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
    ('WITH taken AS (DELETE FROM accounts WHERE random() >= 0 RETURNING id) SELECT count(*) FROM taken');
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
CREATE TRIGGER let_through BEFORE UPDATE OR DELETE ON plain.accounts FOR EACH ROW EXECUTE FUNCTION let_through();
CREATE TRIGGER let_through BEFORE UPDATE OR DELETE ON branched.accounts FOR EACH ROW EXECUTE FUNCTION let_through();
SELECT given_by('DELETE FROM plain.accounts WHERE id = 5') AS on_a_plain_table, given_by('DELETE FROM branched.accounts WHERE id = 5') AS on_the_branch;
CREATE TABLE before_it AS SELECT * FROM branched.accounts;
SET ROLE regress_rb_writer;
SET search_path = shown;
\set VERBOSITY terse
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
