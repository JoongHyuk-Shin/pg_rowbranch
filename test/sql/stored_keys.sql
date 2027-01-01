\setenv PGDATABASE :DBNAME
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
DROP ROLE IF EXISTS regress_rb_owner, regress_rb_writer;
RESET client_min_messages;
CREATE ROLE regress_rb_owner;
CREATE ROLE regress_rb_writer;
CREATE SCHEMA kept AUTHORIZATION regress_rb_owner;
CREATE SCHEMA plain AUTHORIZATION regress_rb_owner;
CREATE SCHEMA branched AUTHORIZATION regress_rb_owner;
CREATE SCHEMA of_the_writer AUTHORIZATION regress_rb_writer;
GRANT USAGE ON SCHEMA kept, plain, branched TO PUBLIC;
GRANT USAGE ON SCHEMA of_the_writer TO regress_rb_owner;

\echo == a value is held wherever a branch keeps its row, and no function is given a row that is not met
SET ROLE regress_rb_owner;
SET search_path = kept;
CREATE SEQUENCE hidden_values_given;
GRANT ALL ON SEQUENCE hidden_values_given TO PUBLIC;
CREATE FUNCTION noted(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF given LIKE 'Hidden%' THEN
        PERFORM nextval('kept.hidden_values_given');
    END IF;
    RETURN pg_catalog.lower(given);
END
$$;
CREATE FUNCTION make_accounts(place name) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('search_path', place || ', kept', true);
    CREATE TABLE accounts (
        id integer PRIMARY KEY, owner text, email text, code integer, nick text, span int4range, badge text,
        CONSTRAINT by_span EXCLUDE USING gist (span WITH &&) WHERE (noted(email) <> 'outside'),
        CONSTRAINT by_badge EXCLUDE USING btree (noted(badge) WITH =) DEFERRABLE
    );
    CREATE UNIQUE INDEX by_email ON accounts (noted(email));
    CREATE UNIQUE INDEX by_code ON accounts (code) WHERE noted(email) <> 'outside';
    CREATE UNIQUE INDEX by_nick ON accounts (nullif(noted(nick), 'none')) NULLS NOT DISTINCT;
    ALTER TABLE accounts ENABLE ROW LEVEL SECURITY;
    CREATE POLICY own_rows ON accounts TO regress_rb_writer USING (owner = 'regress_rb_writer');
    GRANT ALL ON accounts TO regress_rb_writer;
END
$$;
SELECT make_accounts('plain'), make_accounts('branched');
CREATE FUNCTION give(row_id integer, value integer) RETURNS void LANGUAGE sql AS $$
    INSERT INTO branched.accounts
    VALUES (row_id, 'nobody', 'Hidden e' || value, value, CASE value WHEN 2 THEN 'none' ELSE 'Hidden n' || value END, int4range(value * 10, value * 10 + 5), 'Hidden b' || value)
        ON CONFLICT (id) DO UPDATE SET email = excluded.email, code = excluded.code, nick = excluded.nick, span = excluded.span, badge = excluded.badge
$$;
SELECT count(give(n, n)) FROM generate_series(1, 5) AS n;
INSERT INTO branched.accounts VALUES (9, 'regress_rb_writer', 'own', 9, 'own', '[90,95)', 'own');
RESET ROLE;
SELECT rowbranch.enable('branched.accounts');
SELECT rowbranch.create_branch('under');
SET ROLE regress_rb_owner;
SELECT give(2, 12);
SET rowbranch.branch = 'under';
SELECT give(3, 13), give(4, 14);
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('over', 'under');
SET ROLE regress_rb_owner;
SET rowbranch.branch = 'under';
SELECT give(4, 24);
SET rowbranch.branch = 'over';
SELECT give(5, 15);
INSERT INTO plain.accounts SELECT * FROM branched.accounts;
SELECT id, code FROM plain.accounts ORDER BY id;

CREATE VIEW statements AS
SELECT value, kept_in, verb,
       CASE verb WHEN 'UPDATE' THEN format('UPDATE %%I.accounts SET (email, code, nick, span, badge) = (%s) WHERE id = 9 RETURNING id', given)
                 ELSE format('INSERT INTO %%I.accounts VALUES (50, ''regress_rb_writer'', %s)%s RETURNING id', given, CASE verb WHEN 'UPSERT' THEN format(' ON CONFLICT %s DO NOTHING', target) END) END AS statement
  FROM (VALUES (1, 'the table'), (2, 'its history'), (13, 'the branch under'), (14, 'the history of the branch under'), (15, 'the branch'),
               (12, NULL), (3, NULL), (4, NULL), (24, NULL), (5, NULL)) AS v (value, kept_in)
 CROSS JOIN (VALUES (1, '(noted(email))'), (2, '(code) WHERE noted(email) <> ''outside'''), (3, '((nullif(noted(nick), ''none'')))'), (4, 'ON CONSTRAINT by_span'), (5, NULL)) AS i (place, target)
 CROSS JOIN LATERAL (SELECT format('%L, %s, %L, %L::int4range, %L', CASE place WHEN 1 THEN 'HIDDEN E' || value ELSE 'new' END, CASE place WHEN 2 THEN value ELSE 50 END,
                                   CASE WHEN place <> 3 THEN 'new' WHEN value = 2 THEN 'NONE' ELSE 'HIDDEN N' || value END,
                                   CASE place WHEN 4 THEN int4range(value * 10 + 4, value * 10 + 6) ELSE '[500,505)' END, CASE place WHEN 5 THEN 'HIDDEN B' || value ELSE 'new' END)) AS g (given)
 CROSS JOIN (VALUES ('INSERT'), ('UPDATE'), ('UPSERT')) AS s (verb)
 WHERE verb <> 'UPSERT' OR target IS NOT NULL;
GRANT SELECT ON statements TO PUBLIC;
CREATE FUNCTION answer(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    returned integer;
BEGIN
    EXECUTE statement INTO returned;
    RAISE EXCEPTION USING ERRCODE = 'RBOK1', MESSAGE = coalesce('wrote ' || returned, 'wrote nothing');
EXCEPTION
    WHEN SQLSTATE 'RBOK1' THEN
        RETURN SQLERRM;
    WHEN OTHERS THEN
        RETURN SQLSTATE || ' ' || SQLERRM;
END
$$;
CREATE FUNCTION answers(OUT value integer, OUT kept_in text, OUT statement text, OUT on_a_plain_table text, OUT on_the_branch text, OUT hidden_values_given bigint) RETURNS SETOF record LANGUAGE plpgsql AS $$
DECLARE
    one record;
    given_before bigint;
BEGIN
    FOR one IN SELECT * FROM kept.statements LOOP
        value := one.value;
        kept_in := one.kept_in;
        statement := one.statement;
        on_a_plain_table := kept.answer(format(one.statement, 'plain'));
        given_before := nextval('kept.hidden_values_given');
        on_the_branch := kept.answer(format(one.statement, 'branched'));
        hidden_values_given := nextval('kept.hidden_values_given') - given_before - 1;
        RETURN NEXT;
    END LOOP;
END
$$;
SET ROLE regress_rb_writer;
SET search_path = kept;
CREATE TEMP TABLE answered AS SELECT * FROM answers();
SELECT coalesce(kept_in, 'nowhere any more') AS kept_in, count(*) AS statements, count(*) FILTER (WHERE on_a_plain_table ~ '^23') AS refused, count(*) FILTER (WHERE on_a_plain_table = 'wrote nothing') AS skipped,
       count(*) FILTER (WHERE on_the_branch IS DISTINCT FROM on_a_plain_table) AS answered_otherwise_on_the_branch,
       sum(hidden_values_given) FILTER (WHERE on_a_plain_table <> 'wrote nothing') AS hidden_values_given
  FROM answered GROUP BY kept_in ORDER BY min(value);
SELECT * FROM answered WHERE on_the_branch IS DISTINCT FROM on_a_plain_table ORDER BY value, statement;
DROP TABLE answered;
SET ROLE regress_rb_owner;
SET search_path = kept;
DELETE FROM branched.accounts WHERE id = 1 RETURNING id;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('above', 'over');
SET ROLE regress_rb_writer;
SET search_path = kept;
SET rowbranch.branch = 'over';
SELECT nextval('hidden_values_given') AS given_before \gset
INSERT INTO branched.accounts VALUES (1, 'regress_rb_writer', 'new', 50, 'new', '[500,505)', 'new') RETURNING id;
SELECT nextval('hidden_values_given') - :given_before - 1 AS hidden_values_given;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('above'), rowbranch.drop_branch('over'), rowbranch.drop_branch('under');

\echo == the history is not read from end to end, and a value of many versions of a row is looked at once
CREATE TABLE counted (id integer PRIMARY KEY, word text, n integer DEFAULT 0);
CREATE UNIQUE INDEX counted_word ON counted (lower(word));
INSERT INTO counted SELECT n, 'W' || n FROM generate_series(1, 300) AS n;
SELECT rowbranch.enable('counted'), rowbranch.create_branch('counting');
UPDATE counted SET n = n + 1;
DO $$
BEGIN
    FOR nth IN 1..40 LOOP
        PERFORM rowbranch.create_tag('nth_' || nth);
        UPDATE counted SET n = n + 1 WHERE id = 7;
    END LOOP;
END
$$;
CREATE VIEW read_of_the_history AS
SELECT counts.seq_tup_read + counts.idx_tup_fetch AS versions FROM pg_stat_xact_all_tables counts JOIN rowbranch.enabled e ON e.history = counts.relid WHERE e.relid = 'counted'::regclass;
SET rowbranch.branch = 'counting';
SELECT pg_stat_force_next_flush();
BEGIN;
INSERT INTO counted VALUES (500, 'new');
SELECT versions FROM read_of_the_history;
ROLLBACK;
SELECT pg_stat_force_next_flush();
BEGIN;
INSERT INTO counted VALUES (500, 'w7') ON CONFLICT DO NOTHING;
SELECT versions < 150 AS are_few FROM read_of_the_history;
ROLLBACK;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('counting');
SELECT count(rowbranch.drop_tag(name)) FROM rowbranch.tags();

\echo == an index is made over versions that no branch reads and its expression raises an error on
CREATE TABLE shares (id integer PRIMARY KEY, parts integer, note text);
INSERT INTO shares VALUES (1, 0, 'a'), (2, 5, 'b'), (3, 10, 'c');
SELECT rowbranch.enable('shares'), rowbranch.create_branch('sharing'), rowbranch.create_tag('shared');
UPDATE shares SET parts = 4 WHERE id = 1;
\set VERBOSITY terse
CREATE UNIQUE INDEX shares_each ON shares ((100 / parts));
CREATE INDEX shares_each ON shares ((100 / parts));
DROP INDEX shares_each;
ALTER TABLE shares ADD CONSTRAINT shares_each EXCLUDE USING btree ((100 / parts) WITH =);
SET rowbranch.branch = 'sharing';
UPDATE shares SET parts = 2 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('sharing_too', 'sharing');
SET rowbranch.branch = 'sharing';
UPDATE shares SET parts = 0 WHERE id = 1;
UPDATE shares SET parts = 1 WHERE id = 1;
RESET rowbranch.branch;
CREATE UNIQUE INDEX shares_each ON shares ((100 / parts));
SET rowbranch.branch = 'shared';
SET enable_seqscan = off;
SELECT id, parts FROM shares ORDER BY id;
RESET enable_seqscan;
SET rowbranch.branch = 'sharing';
INSERT INTO shares VALUES (4, 25, 'd') RETURNING id;
INSERT INTO shares VALUES (5, 20, 'e') RETURNING id;
INSERT INTO shares VALUES (6, 100, 'f') RETURNING id;
INSERT INTO shares VALUES (7, 90, 'g');
INSERT INTO shares VALUES (7, 0, 'g');
SET rowbranch.branch = 'sharing_too';
INSERT INTO shares VALUES (7, 50, 'g') RETURNING id;
INSERT INTO shares VALUES (8, 49, 'h');
RESET rowbranch.branch;
ALTER TABLE shares ADD COLUMN twice integer GENERATED ALWAYS AS (id * 2) STORED, ALTER note TYPE varchar(10);
ALTER TABLE shares ADD COLUMN drawn double precision DEFAULT random();
SET rowbranch.branch = 'sharing_too';
INSERT INTO shares VALUES (8, 49, 'h');
RESET rowbranch.branch;
DROP INDEX shares_each;
CREATE UNIQUE INDEX CONCURRENTLY shares_each ON shares ((100 / parts)) WHERE id <> 3;
SET rowbranch.branch = 'sharing_too';
INSERT INTO shares VALUES (8, 49, 'h');
INSERT INTO shares VALUES (8, 10, 'h') RETURNING id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('sharing_too'), rowbranch.drop_branch('sharing'), rowbranch.drop_tag('shared');

\echo == a cancel ends the making of an index, it does not leave a version without a key
CREATE FUNCTION slowly(parts integer) RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF parts = 5 THEN
        PERFORM pg_sleep(2);
    END IF;
    RETURN 100 / parts;
END
$$;
CREATE TABLE slow_shares (id integer PRIMARY KEY, parts integer);
CREATE TABLE slower_shares (id integer PRIMARY KEY, parts integer);
INSERT INTO slow_shares VALUES (1, 5);
INSERT INTO slower_shares VALUES (1, 0), (2, 5);
SELECT rowbranch.enable('slow_shares'), rowbranch.enable('slower_shares'), rowbranch.create_tag('slow');
UPDATE slow_shares SET parts = id;
UPDATE slower_shares SET parts = id;
SELECT rowbranch.drop_tag('slow'), rowbranch.create_branch('slowed');
SET statement_timeout = '500ms';
CREATE UNIQUE INDEX slow_shares_each ON slow_shares (slowly(parts));
CREATE UNIQUE INDEX slower_shares_each ON slower_shares (slowly(parts));
RESET statement_timeout;
SELECT rowbranch.drop_branch('slowed');

\echo == a value is held in rows that only another branch still reads, outside a predicate it is not, and the first index in the way is named
CREATE TABLE settled (id integer PRIMARY KEY, word text, n integer);
INSERT INTO settled VALUES (1, 'p', 1), (2, 'q', 2), (3, 'r', 0);
SELECT rowbranch.enable('settled'), rowbranch.create_branch('source');
SET rowbranch.branch = 'source';
UPDATE settled SET word = 'a' WHERE id < 3;
SELECT rowbranch.create_branch('reader', 'source');
SET rowbranch.branch = 'reader';
UPDATE settled SET word = 'z' WHERE id = 1;
RESET rowbranch.branch;
UPDATE settled SET word = 'R' WHERE id = 3;
SET rowbranch.branch = 'source';
SELECT rowbranch.merge_from('main');
UPDATE settled SET word = 'y' WHERE id = 1;
RESET rowbranch.branch;
CREATE UNIQUE INDEX settled_word ON settled (lower(word)) INCLUDE (n);
CREATE UNIQUE INDEX settled_n ON settled (nullif(n, 0)) NULLS NOT DISTINCT WHERE word <> 'outside';
SET rowbranch.branch = 'reader';
INSERT INTO settled VALUES (4, 'A', 4);
INSERT INTO settled VALUES (4, 'inside', 0);
INSERT INTO settled VALUES (4, 'outside', 0) RETURNING id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('reader'), rowbranch.drop_branch('source');
CREATE FUNCTION put_outside() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    new.word := 'outside';
    RETURN new;
END
$$;
CREATE TRIGGER put_outside BEFORE INSERT ON settled FOR EACH ROW EXECUTE FUNCTION put_outside();
SELECT rowbranch.create_branch('triggered');
SELECT layer FROM rowbranch.enabled WHERE relid = 'settled'::regclass \gset
SET rowbranch.branch = 'triggered';
INSERT INTO settled VALUES (4, 'inside', 4) ON CONFLICT DO NOTHING RETURNING id;
SELECT id, word FROM :layer;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('triggered');
SELECT rowbranch.disable('settled');
DROP TRIGGER put_outside ON settled;
ALTER TABLE settled CLUSTER ON settled_word;
SELECT rowbranch.enable('settled'), rowbranch.create_branch('ordered');
SET rowbranch.branch = 'ordered';
INSERT INTO settled VALUES (4, 'd', 4) RETURNING id;
INSERT INTO settled VALUES (5, 'D', 4);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('ordered');

\echo == a write that finds an index made since its snapshot, or one not made to the end
CREATE TABLE late (id integer PRIMARY KEY, word text, n integer);
INSERT INTO late VALUES (1, 'A', 1), (2, 'B', 2);
SELECT rowbranch.enable('late'), rowbranch.create_branch('later');
UPDATE late SET word = 'C', n = 3 WHERE id = 1;
SET rowbranch.branch = 'later';
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM late;
\! psql -X -q -c "CREATE UNIQUE INDEX late_word ON kept.late (lower(word))"
INSERT INTO late VALUES (3, 'a', 4);
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
INSERT INTO late VALUES (3, 'a', 4);
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM late;
\! psql -X -q -c "CREATE UNIQUE INDEX late_n ON kept.late (n)"
INSERT INTO late VALUES (3, 'd', 1);
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
INSERT INTO late VALUES (3, 'd', 1);
BEGIN;
UPDATE pg_index SET indisvalid = false FROM rowbranch.enabled e WHERE relid = 'late'::regclass AND indrelid = history AND indexprs IS NOT NULL;
INSERT INTO late VALUES (3, 'a', 4);
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
BEGIN;
SET LOCAL event_triggers = off;
DO $$
BEGIN
    EXECUTE (SELECT format('DROP INDEX %s', indexrelid::regclass) FROM pg_index, rowbranch.enabled WHERE relid = 'late'::regclass AND indrelid = history AND indexprs IS NOT NULL);
END
$$;
INSERT INTO late VALUES (3, 'a', 4);
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
BEGIN;
UPDATE pg_index SET indisvalid = false FROM rowbranch.enabled e WHERE relid = 'late'::regclass AND indrelid = layer AND NOT indisprimary AND indexprs IS NULL;
INSERT INTO late VALUES (3, 'd', 4);
\echo :LAST_ERROR_SQLSTATE
ROLLBACK;
SELECT min(i.indrelid::oid) = min(e.layer::oid) AS is_made_first_on_the_branches FROM rowbranch.enabled e JOIN pg_index i ON i.indexrelid = (SELECT min(made.indexrelid::oid) FROM pg_index made WHERE made.indrelid IN (e.history, e.layer, e.layer_history) AND made.indexprs IS NOT NULL) WHERE e.relid = 'late'::regclass \gset
\echo :is_made_first_on_the_branches
INSERT INTO late VALUES (3, 'd', 4) RETURNING id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('later');

\echo == a function without a search_path of its own is given no row that the writing role may not read
SET ROLE regress_rb_owner;
CREATE FUNCTION folded(given text) RETURNS text LANGUAGE sql IMMUTABLE AS 'SELECT lower($1)';
CREATE FUNCTION bare(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path = kept AS 'BEGIN RETURN folded(given); END';
SET ROLE regress_rb_writer;
CREATE FUNCTION of_the_writer.folded(given text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS 'BEGIN RAISE NOTICE ''the function of the writer is given %'', given; RETURN lower(given); END';
SET ROLE regress_rb_owner;
CREATE TABLE letters (id integer PRIMARY KEY, owner text, secret text, note text);
INSERT INTO letters VALUES (1, 'nobody', 'Hidden 1', ''), (2, 'regress_rb_writer', 'Own 2', ''), (3, 'nobody', 'Hidden 3', '');
CREATE UNIQUE INDEX letters_secret ON letters (bare(secret));
CREATE UNIQUE INDEX letters_lower ON letters (lower(secret));
CREATE TABLE posted (id integer PRIMARY KEY, secret text);
INSERT INTO posted VALUES (1, 'Hidden 1'), (2, 'Own 2');
CREATE UNIQUE INDEX posted_secret ON posted (bare(secret));
ALTER FUNCTION bare(text) RESET search_path;
ALTER TABLE letters ENABLE ROW LEVEL SECURITY;
CREATE POLICY shown ON letters FOR SELECT USING (owner = 'regress_rb_writer');
CREATE POLICY added ON letters FOR INSERT WITH CHECK (true);
CREATE POLICY changed ON letters FOR UPDATE USING (true);
CREATE POLICY deleted ON letters FOR DELETE USING (true);
GRANT ALL ON letters TO regress_rb_writer;
CREATE VIEW letters_shown AS SELECT id, note FROM letters;
GRANT SELECT, INSERT, DELETE ON letters_shown TO regress_rb_writer;
CREATE TABLE sealed (id integer PRIMARY KEY, secret text, note text);
INSERT INTO sealed VALUES (1, 'Hidden 1', '');
CREATE UNIQUE INDEX sealed_secret ON sealed (folded(secret));
GRANT UPDATE (note) ON sealed TO regress_rb_writer;
CREATE TABLE masked (id integer PRIMARY KEY, secret text, note text);
INSERT INTO masked VALUES (1, 'Hidden 1', 'a'), (2, 'Hidden 2', 'b'), (3, 'Hidden 3', 'c');
CREATE UNIQUE INDEX masked_secret ON masked (folded(secret));
CREATE UNIQUE INDEX masked_note ON masked (folded(note));
CREATE VIEW masked_shown AS SELECT id, note FROM masked;
GRANT SELECT (id, note), INSERT, UPDATE, DELETE ON masked TO regress_rb_writer;
GRANT SELECT, DELETE ON masked_shown TO regress_rb_writer;
CREATE TABLE noted (id integer PRIMARY KEY, secret text, note text);
INSERT INTO noted VALUES (1, 'Hidden 1', 'a'), (2, 'Hidden 2', 'b');
CREATE UNIQUE INDEX noted_note ON noted (folded(note));
GRANT SELECT (id, note), DELETE ON noted TO regress_rb_writer;
ALTER TABLE posted ENABLE ROW LEVEL SECURITY;
CREATE POLICY shown ON posted USING (secret LIKE 'Own%');
GRANT ALL ON posted TO regress_rb_writer;
RESET ROLE;
SELECT rowbranch.enable('noted') \gset
CREATE VIEW copies_without_every_key AS SELECT count(*) AS copies FROM rowbranch.without_keys;
GRANT SELECT ON copies_without_every_key TO PUBLIC;
SELECT rowbranch.enable('letters'), rowbranch.enable('sealed'), rowbranch.enable('masked'), rowbranch.enable('posted'), rowbranch.create_branch('sent');
SET search_path = kept;
SET rowbranch.branch = 'sent';
INSERT INTO masked VALUES (5, 'Own 5', 'e');
DELETE FROM masked WHERE id = 5;
RESET rowbranch.branch;
BEGIN;
UPDATE letters SET note = 'x';
TABLE copies_without_every_key;
ROLLBACK;
SET search_path = of_the_writer, kept;
SET ROLE regress_rb_writer;
SET rowbranch.branch = 'sent';
\set VERBOSITY default
\set SHOW_CONTEXT never
UPDATE letters SET note = 'x';
\echo :LAST_ERROR_SQLSTATE
DELETE FROM masked WHERE id = 1;
\echo :LAST_ERROR_SQLSTATE
\set VERBOSITY terse
UPDATE masked SET note = 'x' WHERE id = 1;
INSERT INTO masked VALUES (1, 'Own 1', 'x') ON CONFLICT DO NOTHING;
MERGE INTO masked USING (VALUES (1)) given (id) ON masked.id = given.id WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT (id, secret) VALUES (given.id, 'Own 1');
MERGE INTO letters_shown shown USING (VALUES (1)) given (id) ON shown.id = given.id WHEN MATCHED THEN DO NOTHING WHEN NOT MATCHED THEN INSERT (id) VALUES (given.id);
INSERT INTO posted VALUES (3, 'Own 3');
MERGE INTO posted USING (VALUES (1)) given (id) ON true WHEN MATCHED THEN DELETE;
MERGE INTO posted USING (VALUES (1), (2)) given (id) ON posted.id = given.id WHEN MATCHED THEN DELETE RETURNING posted.id;
DELETE FROM letters;
DELETE FROM letters_shown WHERE id = 1;
INSERT INTO letters_shown VALUES (1, 'x') ON CONFLICT DO NOTHING;
UPDATE sealed SET note = 'x';
UPDATE letters SET note = 'x' WHERE id > 0 RETURNING id;
RESET rowbranch.branch;
BEGIN;
UPDATE sealed SET note = 'x';
TABLE copies_without_every_key;
ROLLBACK;
BEGIN;
UPDATE letters SET note = 'x' WHERE id > 0;
TABLE copies_without_every_key;
DELETE FROM letters;
TABLE copies_without_every_key;
ROLLBACK;
BEGIN;
DELETE FROM letters_shown WHERE id = 1;
TABLE copies_without_every_key \gset
\echo :copies
ROLLBACK;
BEGIN;
DELETE FROM masked WHERE id = 1 RETURNING id;
TABLE copies_without_every_key;
ROLLBACK;
BEGIN;
DELETE FROM masked_shown WHERE id = 1 RETURNING id;
TABLE copies_without_every_key;
ROLLBACK;
BEGIN;
SET LOCAL search_path = kept;
SET LOCAL rowbranch.branch = 'sent';
INSERT INTO masked VALUES (5, 'Own 5', 'e');
WITH gone AS (DELETE FROM noted WHERE id = 1) INSERT INTO masked VALUES (6, 'Own 6', 'f');
TABLE copies_without_every_key;
ROLLBACK;
TRUNCATE letters;
TABLE copies_without_every_key;
SET rowbranch.branch = 'sent';
\set VERBOSITY default
INSERT INTO letters VALUES (4, 'regress_rb_writer', 'Own 4', '');
\echo :LAST_ERROR_SQLSTATE
\set VERBOSITY terse
UPDATE letters SET note = 'y' WHERE id = 2 RETURNING id;
SET ROLE regress_rb_owner;
SET search_path = kept;
INSERT INTO letters VALUES (4, 'nobody', 'HIDDEN 3', '');
INSERT INTO letters VALUES (4, 'nobody', 'Hidden 4', '') RETURNING id;
SET enable_seqscan = off;
SELECT id, secret, note FROM letters ORDER BY id;
SELECT id FROM letters WHERE bare(secret) = 'hidden 1';
RESET enable_seqscan;
RESET rowbranch.branch;
ALTER FUNCTION bare(text) SET search_path = kept, pg_temp;
DROP INDEX letters_secret;
CREATE UNIQUE INDEX letters_secret ON letters (bare(secret));
SET search_path = of_the_writer, kept;
SET ROLE regress_rb_writer;
SET rowbranch.branch = 'sent';
INSERT INTO letters VALUES (5, 'regress_rb_writer', 'hidden 3', '');
INSERT INTO letters VALUES (5, 'regress_rb_writer', 'Own 5', '') RETURNING id;
UPDATE letters SET note = 'z' RETURNING id;
RESET ROLE;
RESET rowbranch.branch;
SET search_path = kept;

\echo == which copies are without a key is forgotten with the last branch, also where every table is published
CREATE PUBLICATION everything FOR ALL TABLES;
SELECT rowbranch.create_tag('kept');
SELECT rowbranch.create_branch('sent_too');
TABLE copies_without_every_key;
SELECT rowbranch.drop_branch('sent'), rowbranch.drop_branch('sent_too');
TABLE copies_without_every_key;
SELECT rowbranch.create_branch('anew');
TABLE copies_without_every_key;
SELECT rowbranch.drop_branch('anew'), rowbranch.drop_tag('kept');
BEGIN;
SELECT rowbranch.create_branch('open');
\! psql -X -q -c "SET ROLE regress_rb_writer" -c "DELETE FROM kept.masked"
\! psql -X -q -A -t -c "SELECT rowbranch.create_branch('beside_open')"
COMMIT;
SET rowbranch.branch = 'open';
INSERT INTO masked VALUES (4, 'hidden 1', 'd');
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('beside_open'), rowbranch.drop_branch('open');
INSERT INTO masked VALUES (1, 'Hidden 1', 'a');
SELECT rowbranch.create_branch('planned');
CREATE FUNCTION waited(for_lock integer) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    PERFORM pg_advisory_xact_lock_shared(for_lock + 100);
    FOR nth IN 1..3000 LOOP
        EXIT WHEN EXISTS (SELECT 1 FROM pg_locks WHERE locktype = 'advisory' AND objid = for_lock);
        PERFORM pg_sleep(0.01);
    END LOOP;
    RETURN '';
END
$$;
SET rowbranch.branch = 'planned';
\! psql -X -q -c "SELECT kept.waited(306)" -c "SET ROLE regress_rb_writer" -c "DELETE FROM kept.masked" -c "SELECT pg_advisory_lock(206), pg_sleep(1)" > /dev/null &
INSERT INTO masked VALUES (4, waited(206) || 'hidden 1', 'd');
\echo :LAST_ERROR_SQLSTATE
\! psql -X -q -c "SELECT kept.waited(307)" -c "UPDATE pg_index SET indisvalid = false WHERE indexrelid = 'kept.late_word'::regclass" -c "SELECT pg_advisory_lock(207), pg_sleep(1)" > /dev/null &
BEGIN ISOLATION LEVEL REPEATABLE READ;
INSERT INTO late VALUES (4, waited(207) || 'c', 4);
ROLLBACK;
UPDATE pg_index SET indisvalid = true WHERE indexrelid = 'late_word'::regclass;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('planned');
DROP PUBLICATION everything;

\echo == a first write reads the catalogs by their indexes, whatever the session makes of index scans
CREATE TABLE first_written (id integer PRIMARY KEY, word text UNIQUE, n integer UNIQUE DEFERRABLE);
CREATE UNIQUE INDEX first_written_lower ON first_written (lower(word)) WHERE id > 0;
INSERT INTO first_written VALUES (1, 'a', 1), (2, 'b', 2);
SELECT rowbranch.enable('first_written'), rowbranch.create_branch('written'), rowbranch.create_branch('written_below', 'written');
SET rowbranch.branch = 'written';
INSERT INTO first_written VALUES (4, 'd', 4);
SET rowbranch.branch = 'written_below';
INSERT INTO first_written VALUES (5, 'e', 5);
RESET rowbranch.branch;
CREATE TRIGGER put_outside BEFORE INSERT ON first_written FOR EACH ROW EXECUTE FUNCTION put_outside();
DO $$
BEGIN
    FOR nth IN 1..300 LOOP
        EXECUTE format('CREATE TABLE beside_%s (id integer PRIMARY KEY, a text UNIQUE, b integer CHECK (b > 0), c integer)', nth);
    END LOOP;
END
$$;
\setenv PGOPTIONS '-c enable_indexscan=off -c enable_bitmapscan=off -c enable_indexonlyscan=off -c statement_timeout=10s'
\! psql -X -q -A -t -c "BEGIN" -c "SET rowbranch.branch = 'written'" -c "INSERT INTO kept.first_written VALUES (3, 'c', 3)" -c "SELECT sum(seq_tup_read) < 20000 FROM pg_stat_xact_sys_tables"
\! psql -X -q -A -t -c "BEGIN" -c "SET rowbranch.branch = 'written'" -c "UPDATE kept.first_written SET n = 3 - n WHERE n < 3" -c "SET CONSTRAINTS ALL IMMEDIATE" -c "SELECT sum(seq_tup_read) < 20000 FROM pg_stat_xact_sys_tables"
\! psql -X -q -A -t -c "BEGIN" -c "SET rowbranch.branch = 'written'" -c "INSERT INTO kept.first_written VALUES (6, 'f', 6) ON CONFLICT (word) DO NOTHING" -c "SELECT sum(seq_tup_read) < 20000 FROM pg_stat_xact_sys_tables"
DO $$
BEGIN
    PERFORM pg_clear_attribute_stats(schemaname, tablename, attname, inherited) FROM pg_stats WHERE schemaname = 'pg_catalog' AND tablename IN ('pg_class', 'pg_depend', 'pg_index');
    PERFORM pg_clear_relation_stats('pg_catalog', name) FROM unnest(ARRAY['pg_class', 'pg_depend', 'pg_index']) AS name;
END
$$;
\! psql -X -q -A -t -c "BEGIN" -c "SET rowbranch.branch = 'written_below'" -c "SELECT rowbranch.merge_from('written')" -c "SELECT sum(seq_tup_read) < 2000000 FROM pg_stat_xact_sys_tables"
\setenv PGOPTIONS
SELECT rowbranch.drop_branch('written_below'), rowbranch.drop_branch('written');

RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA branched, plain, kept, of_the_writer CASCADE;
DROP OWNED BY regress_rb_owner, regress_rb_writer;
DROP ROLE regress_rb_owner, regress_rb_writer;
RESET client_min_messages;
