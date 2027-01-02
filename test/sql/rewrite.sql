\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_rewrite;
\c regress_rb_rewrite :boot
\setenv PGDATABASE regress_rb_rewrite
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION seen(tbl regclass) RETURNS TABLE (read_on text, rows_seen text) LANGUAGE plpgsql AS $$
DECLARE
    was text := current_setting('rowbranch.branch', true);
BEGIN
    FOR read_on IN SELECT 'main' UNION ALL (SELECT name FROM rowbranch.branch_list ORDER BY layer) LOOP
        PERFORM set_config('rowbranch.branch', read_on, true);
        FOR rows_seen IN EXECUTE format('SELECT t::text FROM %s t ORDER BY id', tbl) LOOP
            RETURN NEXT;
        END LOOP;
    END LOOP;
    PERFORM set_config('rowbranch.branch', coalesce(was, ''), true);
END
$$;
CREATE FUNCTION columns_not_in_step(tbl regclass) RETURNS bigint LANGUAGE sql AS $$
    SELECT count(*)
      FROM rowbranch.enabled e
     CROSS JOIN LATERAL (VALUES (e.history, 5), (e.layer, 2), (e.layer_history, 7)) AS relation_beside(relid, fixed)
     CROSS JOIN LATERAL rowbranch.columns_out_of_step(e.relid, relation_beside.relid, relation_beside.fixed)
     WHERE e.relid = tbl
$$;

CREATE TABLE ticket (id integer PRIMARY KEY, code text NOT NULL UNIQUE, seats integer, price integer CHECK (price >= 0), paid integer GENERATED ALWAYS AS (seats * 10) STORED, note text);
INSERT INTO ticket (id, code, seats, price, note) SELECT i, 'c' || i, i, i * 100, i::text FROM generate_series(1, 6) i;
SELECT rowbranch.enable('ticket');
SELECT rowbranch.create_tag('v1');
UPDATE ticket SET note = '10' WHERE id = 1;
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE ticket SET note = '20', price = 250 WHERE id = 2;
DELETE FROM ticket WHERE id = 3;
INSERT INTO ticket (id, code, seats, price, note) VALUES (7, 'c7', 7, 700, '7');
SELECT rowbranch.create_branch('n', 'b');
UPDATE ticket SET note = '21' WHERE id = 2;
SET rowbranch.branch = 'n';
UPDATE ticket SET note = '70' WHERE id = 7;
INSERT INTO ticket (id, code, seats, price, note) VALUES (3, 'c3', 3, 333, '3');
RESET rowbranch.branch;
UPDATE ticket SET note = '40' WHERE id = 4;
DELETE FROM ticket WHERE id = 5;
SELECT * FROM seen('ticket');
SELECT pk, op FROM rowbranch.diff('b');

\echo == a type changed with an expression that reads another column
ALTER TABLE ticket ALTER COLUMN price TYPE numeric(8,2) USING ticket.price / 100.0 + seats;
SELECT * FROM seen('ticket');
SELECT pk, op FROM rowbranch.diff('b');
SELECT columns_not_in_step('ticket');
CREATE FUNCTION hall() RETURNS text IMMUTABLE LANGUAGE sql AS $$ SELECT 'hall' $$;
ALTER TABLE ticket ALTER COLUMN note TYPE integer USING note::integer, ADD COLUMN place text DEFAULT hall(), ADD COLUMN spare integer;
ALTER TABLE ticket ALTER COLUMN place DROP DEFAULT;
DROP FUNCTION hall();
\echo == a stored column added, its expression changed, then dropped
ALTER TABLE ticket ADD COLUMN worth numeric GENERATED ALWAYS AS (price * ticket.seats) STORED NOT NULL CHECK (worth >= 0);
SELECT * FROM seen('ticket');
ALTER TABLE ticket ALTER COLUMN worth SET EXPRESSION AS (price + 1);
SELECT * FROM seen('ticket');
SELECT pk, op, old_row->'worth' AS was, new_row->'worth' AS is_now FROM rowbranch.diff('b');
SET rowbranch.branch = 'b';
UPDATE ticket SET price = 9 WHERE id = 6 RETURNING worth;
RESET rowbranch.branch;
ALTER TABLE ticket ALTER COLUMN worth DROP EXPRESSION;
UPDATE ticket SET worth = 0 WHERE id = 1;
CREATE ACCESS METHOD regress_rb_other_heap TYPE TABLE HANDLER heap_tableam_handler;
ALTER TABLE ticket SET ACCESS METHOD regress_rb_other_heap;
SELECT count(*) FROM rowbranch.enabled e JOIN pg_class c ON c.oid IN (e.relid, e.history, e.layer, e.layer_history) JOIN pg_am a ON a.oid = c.relam WHERE a.amname = 'regress_rb_other_heap';
SELECT * FROM seen('ticket');
SELECT columns_not_in_step('ticket');
SELECT tag, row_seen FROM rowbranch.history('ticket', '{"id": 5}');
SELECT rowbranch.merge('b');
SELECT * FROM ticket ORDER BY id;
SELECT rowbranch.drop_branch('n');
SELECT rowbranch.drop_branch('b');
SELECT rowbranch.drop_tag('v1');

\echo == what is written before and after the rewrite in one transaction is recorded
CREATE TABLE step (id integer PRIMARY KEY, v integer, w text);
INSERT INTO step SELECT i, i * 10, 'w' || i FROM generate_series(1, 7) i;
SELECT rowbranch.enable('step');
SELECT rowbranch.create_branch('b');
SELECT rowbranch.create_branch('n', 'b');
SELECT rowbranch.create_tag('v2');
BEGIN;
UPDATE step SET v = v + 1 WHERE id = 1;
DELETE FROM step WHERE id = 2;
ALTER TABLE step ALTER COLUMN v TYPE text USING v || '!';
UPDATE step SET v = v || '?' WHERE id IN (1, 3);
UPDATE step SET v = v || '?' WHERE id = 3;
DELETE FROM step WHERE id = 4;
INSERT INTO step VALUES (2, 'again', 'w2'), (8, 'new', 'w8');
UPDATE step SET v = 'newer' WHERE id = 8;
ALTER TABLE step ALTER COLUMN w TYPE integer USING substr(w, 2)::integer;
UPDATE step SET w = 0 WHERE id IN (1, 5);
SELECT * FROM seen('step');
COMMIT;
SELECT * FROM seen('step');
SELECT * FROM rowbranch.diff('b');

\echo == and so on a branch, for the branch made from it
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE step SET v = 'b' WHERE id = 1;
ALTER TABLE step ALTER COLUMN w TYPE bigint;
UPDATE step SET v = v || 'b' WHERE id IN (1, 6);
COMMIT;
SELECT rowbranch.create_branch('m', 'b');
BEGIN;
SET LOCAL rowbranch.branch = 'b';
ALTER TABLE step ALTER COLUMN w TYPE integer;
UPDATE step SET v = v || 'c' WHERE id IN (1, 6);
DELETE FROM step WHERE id = 7;
COMMIT;
SELECT * FROM seen('step') WHERE read_on IN ('b', 'n', 'm');
SELECT pk, op, new_row FROM rowbranch.diff('b');

\echo == rolled back, to a savepoint and whole, and in a DO block
BEGIN;
UPDATE step SET w = 32 WHERE id = 3;
SAVEPOINT before_it;
ALTER TABLE step ALTER COLUMN w TYPE text USING w || 'x';
UPDATE step SET w = 'gone' WHERE id = 3;
ROLLBACK TO before_it;
UPDATE step SET w = 33 WHERE id = 3;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';
COMMIT;
BEGIN;
ALTER TABLE step ALTER COLUMN w TYPE text USING w || 'x';
ROLLBACK;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';
DO $$ BEGIN ALTER TABLE step ALTER COLUMN w TYPE text USING w || 'd'; UPDATE step SET w = w || 'o' WHERE id = 3; END $$;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';
BEGIN;
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE step ALTER COLUMN w TYPE varchar(9) USING w || 'e';
UPDATE step SET w = 'off' WHERE id = 3;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
COMMIT;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';
BEGIN;
ALTER TABLE step ALTER COLUMN w TYPE varchar(8);
SELECT rowbranch.create_branch('late');
UPDATE step SET w = 'later' WHERE id = 3;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';
COMMIT;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(3,%';

\echo == a trigger that writes a row again while its first write after the rewrite is not recorded yet
CREATE FUNCTION write_again() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.v <> 'twice' THEN UPDATE step SET v = 'twice' WHERE id = NEW.id; END IF; RETURN NULL; END $$;
CREATE TRIGGER a_first AFTER INSERT OR UPDATE ON step FOR EACH ROW EXECUTE FUNCTION write_again();
BEGIN;
ALTER TABLE step ALTER COLUMN w TYPE text USING w || '.';
UPDATE step SET v = 'once' WHERE id = 5;
INSERT INTO step VALUES (9, 'once', 'w9');
COMMIT;
SELECT * FROM seen('step') WHERE rows_seen ~ '^\((5|9),';
DROP TRIGGER a_first ON step;
\echo == an event trigger that writes the table before the statement has ended
CREATE FUNCTION write_at_the_end() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE step SET v = 'at the end' WHERE id = 6; END $$;
CREATE EVENT TRIGGER a_first ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION write_at_the_end();
ALTER TABLE step ALTER COLUMN w TYPE varchar(20) USING w || ',';
DROP EVENT TRIGGER a_first;
SELECT * FROM seen('step') WHERE rows_seen LIKE '(6,%';
SELECT rowbranch.drop_branch(name) FROM rowbranch.branch_list WHERE NOT is_tag ORDER BY layer DESC;
SELECT rowbranch.create_tag('ahead');

\echo == only what a branch or a tag reads is converted
CREATE TABLE word (id integer PRIMARY KEY, w text);
INSERT INTO word VALUES (1, '1'), (2, '2'), (3, '3'), (4, '4');
SELECT rowbranch.enable('word');
SELECT rowbranch.create_branch('b');
UPDATE word SET w = 'one' WHERE id = 1;
BEGIN;
SELECT rowbranch.create_tag('undone');
ROLLBACK;
UPDATE word SET w = '11' WHERE id = 1;
DELETE FROM word WHERE id = 4;
INSERT INTO word VALUES (6, 'six');
UPDATE word SET w = '6' WHERE id = 6;
SET rowbranch.branch = 'b';
INSERT INTO word VALUES (5, 'five'), (7, 'seven');
DELETE FROM word WHERE id = 7;
SELECT rowbranch.create_branch('n', 'b');
UPDATE word SET w = 'V' WHERE id = 5;
BEGIN;
SELECT rowbranch.create_branch('undone', 'b');
ROLLBACK;
UPDATE word SET w = '5' WHERE id = 5;
INSERT INTO word VALUES (7, '7');
RESET rowbranch.branch;
\set VERBOSITY default
ALTER TABLE word ALTER COLUMN w TYPE integer USING w::integer;
\set VERBOSITY terse
SELECT rowbranch.drop_branch('n');
ALTER TABLE word ALTER COLUMN w TYPE integer USING w::integer;
SELECT rowbranch.create_tag('v3');
UPDATE word SET w = 0 WHERE id = 2;
\set VERBOSITY default
ALTER TABLE word ADD COLUMN per integer GENERATED ALWAYS AS (10 / w) STORED;
UPDATE word SET w = 1 WHERE id IN (2, 3);
UPDATE word SET w = 13 WHERE id = 1;
ALTER TABLE word ADD COLUMN per integer GENERATED ALWAYS AS (10 / (w - 11)) STORED;
SELECT rowbranch.drop_tag('v3');
ALTER TABLE word ADD COLUMN per integer GENERATED ALWAYS AS (10 / (w - 2)) STORED;
SET rowbranch.branch = 'b';
UPDATE word SET w = 7 WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.drop_tag('v2');
SELECT rowbranch.drop_tag('ahead');
\echo == a value that only a row a branch deleted holds fails it, which SET NOT NULL does too
SET rowbranch.branch = 'b';
UPDATE word SET w = 9 WHERE id = 3;
DELETE FROM word WHERE id = 3;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('other');
ALTER TABLE word ADD COLUMN per integer GENERATED ALWAYS AS (10 / (w - 9)) STORED;
SELECT * FROM seen('word');
SELECT rowbranch.drop_branch('other');
SELECT rowbranch.drop_branch('b');

\echo == rows of a branch that the change makes equal, or that break a constraint of the table then
CREATE TABLE seat (id integer PRIMARY KEY, row_no numeric UNIQUE, side text NOT NULL CHECK (side <> 'none'), spot integer);
INSERT INTO seat VALUES (1, 1, 'left', 1), (2, 2, 'right', 2);
SELECT rowbranch.enable('seat');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
INSERT INTO seat VALUES (3, 2.2, 'aisle', 3);
RESET rowbranch.branch;
ALTER TABLE seat ALTER COLUMN row_no TYPE integer USING row_no::integer;
ALTER TABLE seat ALTER COLUMN side TYPE varchar(5) USING nullif(side, 'aisle');
ALTER TABLE seat ALTER COLUMN side TYPE varchar(5) USING replace(side, 'aisle', 'none');
ALTER TABLE seat ALTER COLUMN side TYPE varchar(4);
ALTER TABLE seat ADD COLUMN held integer GENERATED ALWAYS AS (spot % 2) STORED UNIQUE;
ALTER TABLE seat ADD COLUMN held integer GENERATED ALWAYS AS (nullif(spot, 3)) STORED NOT NULL;
ALTER TABLE seat ADD COLUMN held integer GENERATED ALWAYS AS (spot) STORED CHECK (held < 3);
ALTER TABLE seat ADD COLUMN held integer GENERATED ALWAYS AS (spot) STORED REFERENCES word;
\set VERBOSITY terse
ALTER TABLE seat ALTER COLUMN side TYPE integer USING spot / (id - 1);
\set VERBOSITY default
ALTER TABLE seat ALTER COLUMN side TYPE integer;
SELECT columns_not_in_step('seat');
ALTER TABLE seat DROP COLUMN held;
ALTER TABLE seat ALTER COLUMN row_no TYPE bigint USING row_no * 10;
SET rowbranch.branch = 'b';
INSERT INTO seat VALUES (4, 22, 'left', 4);
INSERT INTO seat VALUES (4, 23, 'none', 4);
INSERT INTO seat VALUES (4, 23, NULL, 4);
INSERT INTO seat VALUES (4, 23, 'left', 4);
RESET rowbranch.branch;
CREATE DOMAIN small AS integer CHECK (VALUE < 4);
ALTER TABLE seat ALTER COLUMN spot TYPE small;
\set VERBOSITY terse

\echo == what is refused
\set VERBOSITY default
ALTER TABLE seat ALTER COLUMN spot TYPE bigint, DROP COLUMN side;
ALTER TABLE seat ADD COLUMN held bigint GENERATED ALWAYS AS (spot) STORED, ADD COLUMN drawn double precision DEFAULT random();
ALTER TABLE seat ALTER COLUMN spot TYPE bigint, ALTER COLUMN side SET DEFAULT 'left';
ALTER TABLE seat ALTER COLUMN side TYPE text USING seat::text;
ALTER TABLE seat ADD COLUMN held double precision GENERATED ALWAYS AS (spot + random()) STORED;
\set VERBOSITY terse
ALTER TABLE seat ALTER COLUMN id TYPE bigint USING id;
ALTER TABLE seat ADD COLUMN held small, DROP COLUMN side;
ALTER TABLE seat ADD COLUMN rb_held integer GENERATED ALWAYS AS (spot) STORED;
ALTER TABLE seat SET UNLOGGED;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE seat ALTER COLUMN spot TYPE bigint;
ROLLBACK;
BEGIN;
SET LOCAL rowbranch.branch = 'b';
DECLARE open_one CURSOR FOR SELECT * FROM seat;
FETCH open_one;
ALTER TABLE seat ALTER COLUMN spot TYPE bigint;
ROLLBACK;
ALTER TABLE seat ADD COLUMN beside integer REFERENCES seat DEFERRABLE INITIALLY DEFERRED;
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE seat SET beside = 1 WHERE id = 3;
ALTER TABLE seat ALTER COLUMN spot TYPE bigint;
ROLLBACK;
ALTER TABLE seat DROP COLUMN beside;
SELECT columns_not_in_step('seat');
SELECT * FROM seen('seat');
SELECT rowbranch.drop_branch('b');

\echo == as the owner of the table, who is no superuser
CREATE ROLE regress_rb_keeper;
CREATE ROLE regress_rb_reader;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_keeper, regress_rb_reader;
GRANT CREATE ON SCHEMA public TO regress_rb_keeper;
SET ROLE regress_rb_keeper;
CREATE TABLE vault (id integer PRIMARY KEY, held text, kept_by text);
CREATE FUNCTION tell(told text) RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE NOTICE '% read as the %', told, CASE current_user WHEN 'regress_rb_keeper' THEN 'owner' WHEN 'regress_rb_reader' THEN 'reader' ELSE 'superuser' END; RETURN told; END $$;
INSERT INTO vault VALUES (1, 'main', 'k'), (2, 'other', 'r');
RESET ROLE;
SELECT rowbranch.enable('vault');
SELECT rowbranch.create_branch('b');
GRANT SELECT, UPDATE ON vault TO regress_rb_reader;
ALTER TABLE vault ENABLE ROW LEVEL SECURITY;
ALTER TABLE vault FORCE ROW LEVEL SECURITY;
CREATE POLICY own ON vault USING (kept_by = 'r');
SET rowbranch.branch = 'b';
UPDATE vault SET held = 'branch' WHERE id = 1;
SET ROLE regress_rb_keeper;
ALTER TABLE vault ALTER COLUMN held TYPE varchar(30) USING tell(held);
ALTER TABLE vault ADD COLUMN told text GENERATED ALWAYS AS (tell(held)) STORED;
SET ROLE regress_rb_reader;
ALTER TABLE vault ALTER COLUMN held TYPE text;
SELECT * FROM vault;
UPDATE vault SET held = 'reader';
RESET ROLE;
ALTER TABLE vault DISABLE ROW LEVEL SECURITY;
ALTER TABLE vault ALTER COLUMN told SET EXPRESSION AS (tell(held || '.'));
SELECT * FROM seen('vault');
SELECT DISTINCT c.relowner::regrole FROM rowbranch.enabled e JOIN pg_class c ON c.oid IN (e.history, e.layer, e.layer_history) WHERE e.relid = 'vault'::regclass;
RESET rowbranch.branch;

\echo == two sessions
SELECT '/tmp/rowbranch_rewrite_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
\setenv ASIDE 'answer=$ROWBRANCH_SCRATCH.$1; shift; psql -X -q -At -v VERBOSITY=terse "$@" > $answer.part 2>&1; mv $answer.part $answer'
\setenv ANSWERS 'for call in "$@"; do for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.$call && break; sleep 0.1; done; echo "$call:"; cat $ROWBRANCH_SCRATCH.$call; rm -f $ROWBRANCH_SCRATCH.$call; done'
CREATE FUNCTION waiters(expected integer) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    waiting bigint;
BEGIN
    FOR attempt IN 1..200 LOOP
        SELECT count(DISTINCT pid) INTO waiting FROM pg_locks WHERE locktype = 'relation' AND NOT granted AND database = (SELECT oid FROM pg_database WHERE datname = current_database());
        EXIT WHEN waiting >= expected;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN waiting;
END
$$;
ALTER TABLE vault DROP COLUMN told;
BEGIN;
SET LOCAL rowbranch.branch = 'b';
UPDATE seat SET spot = 100 WHERE id = 1;
\! sh -c "$ASIDE" - change -c "ALTER TABLE seat ALTER COLUMN spot TYPE text USING spot || 't'" &
SELECT waiters(1) AS changes_waiting;
INSERT INTO seat VALUES (5, 50, 'left', 5);
COMMIT;
\! sh -c "$ANSWERS" - change
SELECT * FROM seen('seat');

BEGIN;
ALTER TABLE seat ALTER COLUMN spot TYPE varchar(3) USING left(spot, 3);
UPDATE seat SET spot = 'm' WHERE id = 2;
\! sh -c "$ASIDE" - create -c "SELECT rowbranch.create_branch('c')" &
SELECT waiters(1) AS creations_waiting;
UPDATE seat SET spot = 'mm' WHERE id = 2;
COMMIT;
\! sh -c "$ANSWERS" - create
UPDATE seat SET spot = 'mmm' WHERE id = 2;
SELECT * FROM seen('seat');

BEGIN;
ALTER TABLE seat ALTER COLUMN spot TYPE text USING spot || '+';
\! sh -c "$ASIDE" - merge -c "SELECT rowbranch.merge('b')" -c "SELECT * FROM seat ORDER BY id" &
SELECT waiters(1) AS merges_waiting;
COMMIT;
\! sh -c "$ANSWERS" - merge

SET rowbranch.branch = 'c';
INSERT INTO seat VALUES (6, 60, 'left', 'c');
RESET rowbranch.branch;
UPDATE vault SET held = 'ahead' WHERE id = 2;
BEGIN;
SELECT rowbranch.merge('c');
\! sh -c "$ASIDE" - change -c "UPDATE vault SET held = 'behind' WHERE id = 2" -c "ALTER TABLE vault ALTER COLUMN held TYPE text USING held || '~'" &
SELECT waiters(1) AS changes_waiting;
COMMIT;
\! sh -c "$ANSWERS" - change
SELECT * FROM seen('vault');

\echo == a transaction whose snapshot is from before the rewrite
CREATE TABLE early (id integer PRIMARY KEY, code integer UNIQUE, w integer, label varchar(9));
INSERT INTO early SELECT i, i, 0, 'l' || i FROM generate_series(1, 5) i;
SELECT rowbranch.enable('early');
SELECT rowbranch.create_branch('e');
SET rowbranch.branch = 'e';
UPDATE early SET w = 1 WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_tag('noon');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM pg_class WHERE relname = 'none';
\! psql -X -q -c "ALTER TABLE early ALTER COLUMN w TYPE bigint"
SAVEPOINT before_it;
SELECT pk FROM rowbranch.diff('c');
SELECT pk FROM rowbranch.diff('e');
ROLLBACK TO before_it;
SELECT rowbranch.drop_branch('e');
ROLLBACK TO before_it;
TRUNCATE early;
ROLLBACK TO before_it;
SET LOCAL rowbranch.branch = 'e';
SELECT count(*) FROM early;
ROLLBACK TO before_it;
SET LOCAL rowbranch.branch = 'e';
INSERT INTO early VALUES (4, 400, 44);
ROLLBACK TO before_it;
SET LOCAL rowbranch.branch = 'e';
INSERT INTO early VALUES (9, 5, 0);
ROLLBACK;
UPDATE early SET w = 7 WHERE id <= 2;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL rowbranch.branch = 'noon';
SELECT count(*) FROM pg_class WHERE relname = 'none';
\! psql -X -q -c "ALTER TABLE early SET ACCESS METHOD regress_rb_other_heap"
SELECT * FROM early ORDER BY id;
ROLLBACK;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL rowbranch.branch = 'e';
SELECT count(*) FROM pg_class WHERE relname = 'none';
\! psql -X -q -c "ALTER TABLE early ADD COLUMN spare integer DEFAULT 6"
SELECT * FROM early ORDER BY id;
COMMIT;
CREATE FUNCTION change_early() RETURNS text LANGUAGE plpgsql AS $$ BEGIN ALTER TABLE early ALTER COLUMN w TYPE integer; RETURN 'changed'; END $$;
CREATE FUNCTION count_early() RETURNS bigint STABLE LANGUAGE plpgsql AS $$ BEGIN RETURN (SELECT count(*) FROM early); END $$;
SET rowbranch.branch = 'e';
SELECT count_early(), change_early(), count_early();
SELECT * FROM early ORDER BY id;
RESET rowbranch.branch;

\echo == a statement that rewrites nothing does not wait for a branch that is being made
BEGIN;
SELECT rowbranch.create_branch('open');
\setenv PGOPTIONS '-c lock_timeout=5s'
\! psql -X -q -v VERBOSITY=terse -c "ALTER TABLE early ADD COLUMN y integer, ALTER COLUMN label TYPE varchar(12), ALTER COLUMN id TYPE integer" -c "ALTER TABLE early SET ACCESS METHOD regress_rb_other_heap"
\setenv PGOPTIONS
SET LOCAL rowbranch.branch = 'open';
UPDATE early SET y = 1, label = 'twelve wide.' WHERE id = 3;
COMMIT;
SELECT * FROM seen('early') WHERE rows_seen LIKE '(3,%';
SELECT rowbranch.drop_branch('open');

\echo == a type that is not one of PostgreSQL under a unique index
CREATE DOMAIN label AS text;
CREATE DOMAIN upto AS integer CHECK (VALUE < 1000);
CREATE TABLE kept (id integer PRIMARY KEY, code integer UNIQUE, part integer, loose integer, span int4range, UNIQUE (part, id), EXCLUDE USING gist (span WITH &&));
CREATE INDEX kept_loose ON kept (loose);
INSERT INTO kept VALUES (1, 1, 1, 1, '[1,2)');
SELECT rowbranch.enable('kept');
\set VERBOSITY default
ALTER TABLE kept ALTER COLUMN code TYPE upto;
\set VERBOSITY terse
ALTER TABLE kept ALTER COLUMN code TYPE label USING code + 1;
ALTER TABLE kept ALTER COLUMN span TYPE label USING 'span';
ALTER TABLE kept ALTER COLUMN id TYPE upto;
ALTER TABLE kept ALTER COLUMN loose TYPE upto;
SELECT pg_typeof(code) AS code, pg_typeof(id) AS id, pg_typeof(loose) AS loose FROM kept;

\echo == a fault behind the change, in a row of one of several branches
CREATE FUNCTION wide(seed text) RETURNS text IMMUTABLE LANGUAGE sql AS $$ SELECT string_agg(md5(seed || n), '') FROM generate_series(1, 200) n $$;
CREATE TABLE fault (id integer PRIMARY KEY, n integer UNIQUE, note text, CHECK (100 / n > -1000));
CREATE INDEX fault_note ON fault (note);
CREATE UNIQUE INDEX fault_expression ON fault ((60 / (n - 40) + n));
INSERT INTO fault VALUES (1, 1, 'a'), (2, 2, 'b'), (3, 3, 'was');
SELECT rowbranch.enable('fault');
SELECT rowbranch.drop_tag('noon');
SELECT rowbranch.create_branch('f' || i) FROM generate_series(1, 4) i;
SELECT rowbranch.create_tag('old');
UPDATE fault SET note = 'is' WHERE id = 3;
SELECT rowbranch.create_branch('f5');
SET rowbranch.branch = 'f3';
INSERT INTO fault VALUES (4, 50, 'c');
SET rowbranch.branch = 'f4';
INSERT INTO fault VALUES (4, 7, 'd');
RESET rowbranch.branch;
\set VERBOSITY default
ALTER TABLE fault ALTER COLUMN n TYPE bigint USING CASE n WHEN 50 THEN 0 ELSE n END;
ALTER TABLE fault ALTER COLUMN n TYPE bigint USING CASE n WHEN 7 THEN 40 ELSE n END;
ALTER TABLE fault ALTER COLUMN n TYPE bigint USING CASE n WHEN 7 THEN 1 ELSE n END;
ALTER TABLE fault ALTER COLUMN note TYPE varchar(9999) USING CASE note WHEN 'c' THEN wide(note) ELSE note END;
ALTER TABLE fault ALTER COLUMN note TYPE varchar(9999) USING CASE note WHEN 'was' THEN wide(note) ELSE note END;
ALTER TABLE fault ALTER COLUMN note TYPE varchar(9999) USING CASE note WHEN 'is' THEN wide(note) ELSE note END;
\set VERBOSITY terse
SELECT columns_not_in_step('fault');
SELECT * FROM seen('fault') WHERE rows_seen LIKE '(4,%';

\echo == a function called for a row that only a branch reads (20) or for a row of main (1), and what it writes meanwhile
CREATE FUNCTION strike(v text, at text, run_on text, stated text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    IF v = at THEN
        PERFORM set_config('rowbranch.branch', run_on, true);
        EXECUTE stated;
        PERFORM set_config('rowbranch.branch', '', true);
    END IF;
    RETURN v;
END
$$;
CREATE TABLE holder (id integer PRIMARY KEY);
CREATE TABLE score (id integer PRIMARY KEY, v text, note text, holder integer REFERENCES holder ON DELETE CASCADE);
CREATE TABLE other_score (id integer PRIMARY KEY, v text);
INSERT INTO holder VALUES (1), (2), (3);
INSERT INTO score VALUES (1, '1', 'n', 1), (2, '2', 'n', 1);
INSERT INTO other_score VALUES (1, 'o');
SELECT rowbranch.enable('holder'), rowbranch.enable('score'), rowbranch.enable('other_score');
SELECT rowbranch.create_branch('g');
SET rowbranch.branch = 'g';
UPDATE score SET v = '20' WHERE id = 2;
SELECT rowbranch.create_branch('h', 'g');
RESET rowbranch.branch;
INSERT INTO score VALUES (3, '3', 'n', 1);
\set VERBOSITY default
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '1', 'main', 'DELETE FROM public.score WHERE id = 1');
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '20', 'main', 'DELETE FROM public.score WHERE id = 1');
\set VERBOSITY terse
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '20', 'main', 'TRUNCATE public.score');
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '20', 'g', 'SELECT rowbranch.merge_from(''main'')');
ALTER TABLE score ALTER COLUMN v TYPE integer USING strike(v, '1', 'g', 'UPDATE public.score SET note = ''w'' WHERE id = 1')::integer;
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '1', 'g', 'SELECT FROM public.score WHERE id = 1 FOR UPDATE');
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '1', 'main', 'ALTER TABLE public.other_score ALTER COLUMN v TYPE text USING public.strike(v, ''o'', ''main'', ''DELETE FROM public.score WHERE id = 1'')');
ALTER TABLE score ADD CONSTRAINT strikes CHECK (strike(v, '1!', 'main', 'DELETE FROM public.score WHERE id = 1') <> '');
ALTER TABLE score ALTER COLUMN v TYPE text USING v || '!';
ALTER TABLE score DROP CONSTRAINT strikes;
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(strike(strike(v, '1', 'main', 'UPDATE public.other_score SET v = ''w'''), '2', 'main', 'DELETE FROM public.score WHERE id = 0'), '20', 'g', 'DELETE FROM public.holder WHERE id = 3') || '?';
SELECT id, v FROM score ORDER BY id;
SELECT v FROM other_score;
SET rowbranch.branch = 'g';
SELECT id, v FROM score ORDER BY id;
SELECT id FROM holder ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '20?', 'main', 'SELECT rowbranch.drop_branch(''h'')');
ALTER TABLE score ALTER COLUMN v TYPE text USING strike(v, '20?', 'main', 'SELECT rowbranch.drop_branch(''g'')');
SELECT name FROM rowbranch.branch_list WHERE name IN ('g', 'h');

\c :home :boot
DROP DATABASE regress_rb_rewrite;
DROP ROLE regress_rb_keeper, regress_rb_reader;
