\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE SCHEMA plain;
CREATE SCHEMA held;
SELECT format('SET search_path = %s;', s),
       'CREATE TABLE seat (id integer PRIMARY KEY, place integer, turn integer, span int4range, note text, CONSTRAINT seat_place UNIQUE (place) DEFERRABLE, CONSTRAINT seat_turn UNIQUE (turn) DEFERRABLE INITIALLY DEFERRED, CONSTRAINT seat_span EXCLUDE USING gist (span WITH &&) WHERE (note IS NULL) DEFERRABLE)',
       'CREATE TABLE pass (id integer PRIMARY KEY, code text, zones integer[], CONSTRAINT pass_code UNIQUE NULLS NOT DISTINCT (code, zones) DEFERRABLE INITIALLY DEFERRED)',
       'INSERT INTO seat SELECT n, n, n, int4range(n * 10, n * 10 + 5) FROM generate_series(1, 5) AS n',
       'INSERT INTO pass VALUES (1, NULL, NULL), (2, ''a'', NULL), (3, ''a'', ''{1}'')'
  FROM unnest(ARRAY['plain', 'held']) AS s \gexec
SET search_path = held, public;
SELECT rowbranch.enable('seat'), rowbranch.enable('pass');
SELECT rowbranch.create_branch('b');
\pset format unaligned
SELECT c.relname LIKE 'layer%' AS on_the_layer, pg_get_constraintdef(k.oid) AS holds
  FROM pg_constraint k JOIN pg_class c ON c.oid = k.conrelid
 WHERE c.relnamespace = 'rowbranch_storage'::regnamespace AND k.contype = 'x' ORDER BY k.oid;
\pset format aligned

CREATE FUNCTION answers_of(schema_name text, statements text[]) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    answers text[] := '{}';
    stated text;
    code text;
    said text;
    shown text;
    written bigint;
BEGIN
    PERFORM set_config('search_path', schema_name || ', public', true);
    BEGIN
        FOREACH stated IN ARRAY statements || 'SET CONSTRAINTS ALL IMMEDIATE'::text LOOP
            EXECUTE stated;
            GET DIAGNOSTICS written = ROW_COUNT;
            answers := answers || CASE WHEN stated LIKE 'SET %' THEN 'set' ELSE written || ' written' END;
        END LOOP;
        SELECT string_agg(s::text, ' ' ORDER BY s.id) INTO said FROM seat s;
        SELECT concat_ws(' ', said, string_agg(p::text, ' ' ORDER BY p.id)) INTO said FROM pass p;
        RAISE EXCEPTION USING ERRCODE = 'ZZ999', MESSAGE = md5(said);
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS code = RETURNED_SQLSTATE, said = MESSAGE_TEXT, shown = PG_EXCEPTION_DETAIL;
        answers := answers || CASE WHEN code = 'ZZ999' THEN 'rows ' || said ELSE concat_ws(' ', code, said, shown) END;
    END;
    RETURN array_to_string(answers, ', ');
END
$$;
CREATE TABLE cases (place integer GENERATED ALWAYS AS IDENTITY, what text, statements text[]);
INSERT INTO cases (what, statements) VALUES
    ('two values change places in one statement', ARRAY['UPDATE seat SET place = 3 - place WHERE id IN (1, 2)']),
    ('two values change places in two statements, asked at the end of each', ARRAY['UPDATE seat SET place = 2 WHERE id = 1', 'UPDATE seat SET place = 1 WHERE id = 2']),
    ('the same, asked later', ARRAY['SET CONSTRAINTS seat_place DEFERRED', 'UPDATE seat SET place = 2 WHERE id = 1', 'UPDATE seat SET place = 1 WHERE id = 2']),
    ('two values change places in two statements, asked at the commit', ARRAY['UPDATE seat SET turn = 2 WHERE id = 1', 'UPDATE seat SET turn = 1 WHERE id = 2']),
    ('two spans change places', ARRAY['UPDATE seat SET span = int4range(30 - lower(span), 35 - lower(span)) WHERE id IN (1, 2)']),
    ('a value of an inherited row', ARRAY['INSERT INTO seat (id, place) VALUES (6, 1)']),
    ('a value of a row of the branch', ARRAY['INSERT INTO seat (id, place) VALUES (6, 60)', 'INSERT INTO seat (id, place) VALUES (7, 60)']),
    ('a value of an inherited row, asked at the commit', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 1)', 'INSERT INTO seat (id, turn) VALUES (7, 70)']),
    ('a value of an inherited row, asked when the constraint is set', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 1)', 'SET CONSTRAINTS seat_turn IMMEDIATE', 'INSERT INTO seat (id) VALUES (8)']),
    ('a span of an inherited row', ARRAY['UPDATE seat SET span = ''[21,23)'' WHERE id = 1']),
    ('a span outside the condition of the constraint', ARRAY['UPDATE seat SET span = ''[21,23)'', note = ''x'' WHERE id = 1', 'UPDATE seat SET note = NULL WHERE id = 1']),
    ('a value given up before the commit', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 1)', 'DELETE FROM seat WHERE id = 1']),
    ('a new row taken back before the commit', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 1)', 'DELETE FROM seat WHERE id = 6']),
    ('a new row changed before the commit', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 1)', 'UPDATE seat SET turn = 6 WHERE id = 6']),
    ('a row under another key', ARRAY['UPDATE seat SET id = 6, turn = 1 WHERE id = 2']),
    ('every row under another key', ARRAY['UPDATE seat SET id = id + 10']),
    ('another column', ARRAY['UPDATE seat SET note = ''x''', 'INSERT INTO seat (id) VALUES (6), (7)']),
    ('ON CONFLICT without a target', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 6) ON CONFLICT DO NOTHING']),
    ('ON CONFLICT with the constraint as its target', ARRAY['INSERT INTO seat (id, turn) VALUES (6, 6) ON CONFLICT (turn) DO NOTHING']),
    ('ON CONFLICT with the key as its target', ARRAY['INSERT INTO seat (id, turn) VALUES (1, 2) ON CONFLICT (id) DO UPDATE SET turn = excluded.turn']),
    ('MERGE', ARRAY['MERGE INTO seat USING (VALUES (1, 2), (6, 6)) AS given (id, turn) ON seat.id = given.id WHEN MATCHED THEN UPDATE SET turn = given.turn WHEN NOT MATCHED THEN INSERT (id, turn) VALUES (given.id, given.turn)']),
    ('null is a value', ARRAY['INSERT INTO pass VALUES (4, NULL, NULL)']),
    ('null in one of two columns', ARRAY['INSERT INTO pass VALUES (4, ''a'', NULL)']),
    ('null is not an empty array', ARRAY['INSERT INTO pass VALUES (4, ''b'', NULL), (5, ''b'', ''{}'')']);
SET rowbranch.branch = 'b';
SELECT c.what, answered.on_the_plain_table, CASE WHEN answered.on_the_branch <> answered.on_the_plain_table THEN answered.on_the_branch END AS otherwise_on_the_branch
  FROM cases c CROSS JOIN LATERAL (SELECT answers_of('plain', c.statements), answers_of('held', c.statements)) AS answered (on_the_plain_table, on_the_branch) ORDER BY c.place;
CREATE FUNCTION plan_of_the_question(held_by regclass) RETURNS json LANGUAGE plpgsql SET enable_seqscan = off AS $$
DECLARE
    plan json;
BEGIN
    EXECUTE (SELECT 'EXPLAIN (COSTS OFF, GENERIC_PLAN, FORMAT JSON) ' || question FROM rowbranch.question_about_a_value(held_by)) INTO plan;
    RETURN plan;
END
$$;
SELECT plan_of_the_question('pass_code')::text ~ '"Index Cond": "[^"]*ARRAY\[code\]' AS reads_the_rows_of_the_branch_by_their_index;

BEGIN;
INSERT INTO plain.seat (id, turn) VALUES (6, 1);
COMMIT;
BEGIN;
INSERT INTO seat (id, turn) VALUES (6, 1);
COMMIT;
BEGIN;
INSERT INTO seat (id, turn) VALUES (6, 1);
ALTER TABLE seat RENAME CONSTRAINT seat_turn TO seat_round;
SET CONSTRAINTS seat_round IMMEDIATE;
ROLLBACK;
BEGIN;
INSERT INTO seat (id, turn) VALUES (6, 6);
ALTER TABLE seat ADD COLUMN extra integer;
ROLLBACK;

SELECT rowbranch.create_branch('under', 'b');
BEGIN;
INSERT INTO seat (id, turn) VALUES (6, 6);
SET LOCAL rowbranch.branch = 'under';
INSERT INTO seat (id, turn) VALUES (7, 6);
COMMIT;
BEGIN;
INSERT INTO seat (id, turn) VALUES (8, 7);
SET LOCAL rowbranch.branch = 'under';
INSERT INTO seat (id, turn) VALUES (8, 6);
COMMIT;

CREATE ROLE regress_rb_sitter;
GRANT USAGE ON SCHEMA held, plain TO regress_rb_sitter;
GRANT INSERT ON seat, plain.seat TO regress_rb_sitter;
ALTER TABLE seat ENABLE ROW LEVEL SECURITY;
CREATE POLICY writes_only ON seat TO regress_rb_sitter USING (false) WITH CHECK (true);
\set VERBOSITY default
\set SHOW_CONTEXT never
INSERT INTO seat (id, turn) VALUES (9, 1);
SET ROLE regress_rb_sitter;
INSERT INTO plain.seat (id, turn) VALUES (9, 1);
INSERT INTO seat (id, turn) VALUES (9, 1);
INSERT INTO plain.seat (id, span) VALUES (9, '[11,12)');
INSERT INTO seat (id, span) VALUES (9, '[11,12)');
RESET ROLE;
INSERT INTO seat (id, turn) VALUES (9, 1);
\set VERBOSITY terse
ALTER TABLE seat DISABLE ROW LEVEL SECURITY;

BEGIN;
INSERT INTO seat (id, turn) VALUES (9, 1);
SELECT rowbranch.create_branch('never', 'b');
ROLLBACK;
BEGIN;
INSERT INTO seat (id, turn) VALUES (9, 1);
SELECT rowbranch.merge('b');
ROLLBACK;
RESET rowbranch.branch;
BEGIN;
INSERT INTO seat (id, turn) VALUES (9, 1);
SET LOCAL rowbranch.branch = 'b';
SELECT rowbranch.merge_from('main');
ROLLBACK;
BEGIN;
INSERT INTO seat (id, turn) VALUES (9, 9);
SELECT rowbranch.create_branch('at_once');
COMMIT;

SELECT rowbranch.create_branch('taker');
UPDATE seat SET place = 3 - place WHERE id IN (1, 2);
SET rowbranch.branch = 'taker';
UPDATE seat SET note = 'x' WHERE id IN (1, 2);
SELECT rowbranch.merge_from('main');
SELECT id, place, note FROM seat WHERE id IN (1, 2) ORDER BY id;
INSERT INTO seat (id, turn) VALUES (10, 100);
RESET rowbranch.branch;
INSERT INTO seat (id, turn) VALUES (11, 100);
SET rowbranch.branch = 'taker';
SELECT rowbranch.merge_from('main');
UPDATE seat SET place = 9 - place WHERE id IN (4, 5);
UPDATE seat SET turn = 10 WHERE id = 10;
RESET rowbranch.branch;
SELECT rowbranch.merge('taker');
SELECT id, place, turn FROM seat WHERE id IN (4, 5, 10) ORDER BY id;

SELECT rowbranch.create_branch('owner'), rowbranch.create_branch('under_owner', 'owner');
SET rowbranch.branch = 'owner';
UPDATE seat SET turn = 30 WHERE id = 3;
UPDATE seat SET place = 70 WHERE id = 4;
RESET rowbranch.branch;
UPDATE seat SET place = 70 WHERE id = 3;
SET rowbranch.branch = 'owner';
SELECT rowbranch.merge_from('main');
UPDATE seat SET place = 71, span = '[401,403)' WHERE id = 4;
RESET rowbranch.branch;
UPDATE seat SET span = '[400,402)' WHERE id = 3;
SET rowbranch.branch = 'owner';
SELECT rowbranch.merge_from('main');
UPDATE seat SET span = '[402,403)' WHERE id = 4;
SELECT rowbranch.create_branch('under_the_owner', 'owner');
BEGIN;
UPDATE seat SET turn = 31 WHERE id = 4;
UPDATE seat SET turn = 31 WHERE id = 5;
UPDATE seat SET turn = 32 WHERE id = 4;
SELECT rowbranch.merge_from('main');
UPDATE seat SET turn = 33 WHERE id = 5;
UPDATE seat SET turn = 31 WHERE id = 4;
COMMIT;
SELECT id, place, turn, span FROM seat WHERE id IN (3, 4, 5) ORDER BY id;
SET search_path = held, public, plain;
INSERT INTO seat (id, turn) VALUES (12, 31);
SET search_path = held, public;
RESET rowbranch.branch;

CREATE TABLE berth (id integer PRIMARY KEY, span int4range, note text, CONSTRAINT berth_span EXCLUDE USING gist (span WITH &&) DEFERRABLE);
INSERT INTO berth VALUES (1, '[1,3)'), (2, '[50,52)');
SELECT rowbranch.enable('berth');
SET rowbranch.branch = 'owner';
UPDATE berth SET note = 'by the owner' WHERE id = 1;
UPDATE berth SET span = '[11,13)' WHERE id = 2;
RESET rowbranch.branch;
UPDATE berth SET span = '[2,12)' WHERE id = 1;
SET rowbranch.branch = 'owner';
SELECT rowbranch.merge_from('main');
UPDATE berth SET span = '[12,14)' WHERE id = 2;
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
DROP TABLE berth;
CREATE TYPE public.shade AS ENUM ('red', 'green', 'blue');
CREATE DOMAIN public.paint AS public.shade;
CREATE DOMAIN public.coat AS public.paint;
CREATE TABLE door (id integer PRIMARY KEY, colour public.coat, inside public.paint DEFAULT 'red', CONSTRAINT door_colour UNIQUE (colour, inside) DEFERRABLE);
INSERT INTO door VALUES (1, 'red'), (2, 'green');
SELECT rowbranch.enable('door');
SET rowbranch.branch = 'owner';
UPDATE door SET colour = (CASE id WHEN 1 THEN 'green' ELSE 'red' END)::public.paint;
INSERT INTO door VALUES (3, 'green');
INSERT INTO door VALUES (3, 'blue'), (4, 'blue');
RESET rowbranch.branch;
\pset format unaligned
SELECT e.relid::regclass AS table_name, t.tgenabled AS copies_ask_by_themselves, count(*)
  FROM rowbranch.enabled e JOIN pg_trigger t ON t.tgrelid = e.layer AND t.tgfoid = 'unique_key_recheck'::regproc GROUP BY 1, 2 ORDER BY 1, 2;
ALTER TABLE door ALTER COLUMN inside TYPE public.shade;
SELECT t.tgenabled AS copy_asks_by_itself_after_the_change
  FROM rowbranch.enabled e JOIN pg_trigger t ON t.tgrelid = e.layer AND t.tgfoid = 'unique_key_recheck'::regproc WHERE e.relid = 'door'::regclass GROUP BY 1;
\pset format aligned
CREATE TABLE booked (id integer PRIMARY KEY, during int4range, note text, CONSTRAINT booked_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE);
INSERT INTO booked VALUES (1, '[1,3)', 'main');
SELECT rowbranch.enable('booked');
ALTER TABLE booked ALTER COLUMN note TYPE varchar(10), ALTER COLUMN during TYPE int4range;
SET rowbranch.branch = 'owner';
BEGIN;
SET CONSTRAINTS booked_apart DEFERRED;
INSERT INTO booked VALUES (2, '[5,7)', 'one'), (3, '[6,8)', 'two');
COMMIT;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('under_the_owner'), rowbranch.drop_branch('under_owner'), rowbranch.drop_branch('owner');
DROP TABLE booked;

CREATE TYPE public.pair AS (one integer, other integer);
CREATE TABLE slot (id integer PRIMARY KEY, place integer, is_held boolean, note text, colour public.shade, both_sides public.pair,
    CONSTRAINT slot_place EXCLUDE USING btree (place WITH =) WHERE (is_held) DEFERRABLE,
    CONSTRAINT slot_note EXCLUDE USING btree (lower(note) WITH =) DEFERRABLE,
    CONSTRAINT slot_colour UNIQUE (colour) DEFERRABLE,
    CONSTRAINT slot_both UNIQUE (both_sides) DEFERRABLE);
INSERT INTO slot VALUES (1, 1, true, 'a', 'red', '(1,1)'), (2, 2, true, 'b', 'green', '(2,2)');
SELECT rowbranch.enable('slot');
SELECT rowbranch.create_branch('slots');
SET rowbranch.branch = 'slots';
INSERT INTO slot VALUES (3, 1, false, 'c', 'blue', '(1,1)');
UPDATE slot SET is_held = true WHERE id = 3;
UPDATE slot SET note = 'A' WHERE id = 3;
RESET rowbranch.branch;
BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE slot ALTER COLUMN colour TYPE public.paint;
COMMIT;
SET rowbranch.branch = 'slots';
UPDATE slot SET colour = 'red' WHERE id = 3;
UPDATE slot SET colour = (CASE id WHEN 1 THEN 'blue' ELSE 'red' END)::public.shade WHERE id IN (1, 3);
UPDATE slot SET place = 3 - place WHERE id IN (1, 2);
ANALYZE slot;
UPDATE slot SET place = 3 - place WHERE id IN (1, 2);
UPDATE slot SET place = 2 WHERE id = 1;
ALTER TABLE slot ADD COLUMN extra integer DEFAULT 1;
UPDATE slot SET place = 3 - place WHERE id IN (1, 2);
UPDATE slot SET place = 1 WHERE id = 1;
ALTER TABLE slot ALTER COLUMN place TYPE bigint;
UPDATE slot SET place = 3 - place WHERE id IN (1, 2);
UPDATE slot SET place = 2 WHERE id = 1;
ALTER TABLE slot RENAME COLUMN place TO spot;
ALTER TABLE slot RENAME TO opening;
UPDATE opening SET spot = 3 - spot WHERE id IN (1, 2);
UPDATE opening SET spot = 1 WHERE id = 1;
SELECT * FROM opening ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('slots');

CREATE DOMAIN bag AS integer[];
CREATE TABLE sack (id integer PRIMARY KEY, v16 bag);
SELECT rowbranch.enable('sack');
SELECT format('CREATE TABLE %I (id integer PRIMARY KEY, place integer, %s, CONSTRAINT %s UNIQUE (place) DEFERRABLE, CONSTRAINT %s UNIQUE NULLS NOT DISTINCT (%s%s) DEFERRABLE);', named,
              string_agg(format('v%s %s', n, CASE n WHEN 15 THEN 'text' WHEN 16 THEN 'bag' ELSE 'integer[]' END), ', '), named || '_place', named || '_values', string_agg(format('v%s', n), ', ') FILTER (WHERE n < 17), last_one),
       format('INSERT INTO %I (id, place) VALUES (1, 1);', named), format('SELECT rowbranch.enable(%L);', named)
  FROM (VALUES ('wide', ') INCLUDE (v17'), ('wider', ', v17')) AS made(named, last_one) CROSS JOIN generate_series(1, 17) AS n GROUP BY named, last_one ORDER BY named \gexec
SELECT rowbranch.create_branch('widths');
SET rowbranch.branch = 'widths';
INSERT INTO wide (id, place) VALUES (2, 2);
INSERT INTO wider (id, place) VALUES (2, 2);
INSERT INTO wider (id, place) VALUES (3, 1);
UPDATE wider SET place = 3 - place;
RESET rowbranch.branch;
ALTER TABLE wider DROP CONSTRAINT wider_values;
ALTER TABLE wider ADD CONSTRAINT wider_values UNIQUE NULLS NOT DISTINCT (v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12, v13, v14, v15, v16, v17) DEFERRABLE;
SELECT rowbranch.merge('widths');
SET rowbranch.branch = 'widths';
UPDATE wider SET v17 = '{1}' WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.merge('widths');
SELECT id, place, v17 FROM wider ORDER BY id;
CREATE SEQUENCE drawn_from;
ALTER TABLE wide ADD COLUMN drawn double precision DEFAULT random(), ALTER COLUMN v16 TYPE integer[];
ALTER TABLE wide ALTER COLUMN v16 TYPE integer[], ALTER COLUMN v15 TYPE bpchar COLLATE "C", ADD COLUMN drawn bigint DEFAULT nextval('drawn_from');
ALTER TABLE wide ALTER COLUMN v15 TYPE text[] USING string_to_array(v15, ','), ALTER COLUMN v16 TYPE integer[];
CREATE TABLE bags (v16 bag);
ALTER TABLE sack INHERIT bags;
ALTER TABLE wide INHERIT bags;
SELECT format('CREATE TYPE row_of_bags AS (id integer, %s)', string_agg(format('v%s %s', n, CASE n WHEN 16 THEN 'bag' ELSE 'integer[]' END), ', ')),
       format('CREATE TABLE typed OF row_of_bags (PRIMARY KEY (id), CONSTRAINT typed_values UNIQUE NULLS NOT DISTINCT (%s) DEFERRABLE)', string_agg(format('v%s', n), ', ')) FROM generate_series(1, 16) AS n \gexec
INSERT INTO typed (id) VALUES (1);
SELECT rowbranch.enable('typed');
ALTER TABLE wide ALTER COLUMN v15 TYPE text[] USING string_to_array(v15, ',');
ALTER TABLE bags ALTER COLUMN v16 TYPE integer[];
ALTER TYPE row_of_bags ALTER ATTRIBUTE v16 TYPE integer[] CASCADE;
ALTER TABLE wider ADD CONSTRAINT wider_beside UNIQUE (v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12, v13, v14, v15, v16, v17) DEFERRABLE;
ALTER TABLE wider ADD COLUMN extra integer;
ALTER TABLE wider ALTER COLUMN v15 TYPE text[] USING string_to_array(v15, ',');
ALTER TABLE wider ALTER COLUMN v16 TYPE integer[];
SELECT format('CREATE TABLE many (id integer PRIMARY KEY, %s, CONSTRAINT many_beside UNIQUE (%s) DEFERRABLE)', string_agg(format('v%s %s', n, CASE n WHEN 31 THEN 'bag' ELSE 'integer' END), ', '), string_agg(format('v%s', n), ', ')),
       'SELECT rowbranch.enable(''many'')',
       format('ALTER TABLE many ALTER COLUMN v31 TYPE integer[], ADD CONSTRAINT many_values UNIQUE NULLS NOT DISTINCT (%s) DEFERRABLE', string_agg(format('v%s', n), ', ')),
       format('CREATE UNIQUE INDEX many_index ON many (%s) NULLS NOT DISTINCT', string_agg(format('v%s', n), ', ')),
       'ALTER TABLE many ADD CONSTRAINT many_taken UNIQUE USING INDEX many_index DEFERRABLE' FROM generate_series(1, 31) AS n \gexec
SET rowbranch.branch = 'widths';
INSERT INTO wide (id, place) VALUES (3, 3);
INSERT INTO typed (id) VALUES (2);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('widths');

ALTER TABLE seat ADD COLUMN row_number integer;
SET rowbranch.branch = 'taker';
UPDATE seat SET row_number = 1 WHERE id IN (4, 5);
RESET rowbranch.branch;
ALTER TABLE seat ADD CONSTRAINT seat_row UNIQUE (row_number) DEFERRABLE;
SET rowbranch.branch = 'taker';
UPDATE seat SET row_number = 2 WHERE id = 5;
RESET rowbranch.branch;
ALTER TABLE seat ADD CONSTRAINT seat_row UNIQUE (row_number) DEFERRABLE;
SET rowbranch.branch = 'taker';
UPDATE seat SET row_number = 1 WHERE id = 5;
RESET rowbranch.branch;
ALTER TABLE seat DROP CONSTRAINT seat_row, ADD CONSTRAINT seat_row UNIQUE (row_number);
SET rowbranch.branch = 'taker';
UPDATE seat SET row_number = 1 WHERE id = 5;
RESET rowbranch.branch;
ALTER TABLE seat DROP CONSTRAINT seat_span, ADD CONSTRAINT seat_span EXCLUDE USING gist (span WITH &&) WHERE (note IS NULL);
SET rowbranch.branch = 'taker';
UPDATE seat SET span = '[90,92)' WHERE id = 4;
UPDATE seat SET span = '[91,93)' WHERE id = 5;
INSERT INTO pass VALUES (4, 'b', NULL), (5, 'b', '{}');
RESET rowbranch.branch;
ALTER TABLE pass DROP CONSTRAINT pass_code;
ALTER TABLE pass ADD CONSTRAINT pass_code UNIQUE NULLS NOT DISTINCT (code, zones) DEFERRABLE;
SET rowbranch.branch = 'taker';
INSERT INTO pass VALUES (6, 'b', NULL);
INSERT INTO pass VALUES (6, 'b', '{}');
BEGIN;
SET CONSTRAINTS door_colour DEFERRED;
INSERT INTO door VALUES (3, 'green');
SAVEPOINT a_check_waits;
ALTER TABLE door DROP CONSTRAINT door_colour;
ROLLBACK TO a_check_waits;
TRUNCATE door;
ROLLBACK TO a_check_waits;
COMMIT;
RESET rowbranch.branch;

CREATE TYPE tint AS ENUM ('red');
CREATE DOMAIN shelf AS integer;
CREATE TABLE paint (id integer PRIMARY KEY, tint tint, shelf integer, CONSTRAINT paint_held UNIQUE (tint, shelf), CONSTRAINT paint_apart EXCLUDE ((shelf + 0) WITH =));
CREATE TABLE stain (id integer PRIMARY KEY, tint tint, shelf integer, CONSTRAINT stain_held UNIQUE (tint, shelf));
SELECT rowbranch.enable('paint'), rowbranch.enable('stain');
CREATE FUNCTION is_same_tint(a tint, b tint) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'enum_eq';
CREATE FUNCTION order_of_tints(a tint, b tint) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS 'enum_cmp';
CREATE OPERATOR = (LEFTARG = tint, RIGHTARG = tint, FUNCTION = is_same_tint);
CREATE OPERATOR CLASS tints DEFAULT FOR TYPE tint USING btree AS OPERATOR 3 =, FUNCTION 1 order_of_tints(tint, tint);
ALTER TABLE paint ADD CONSTRAINT paint_not_held UNIQUE (tint, shelf);
ALTER TABLE paint ALTER COLUMN shelf TYPE shelf;
ALTER TABLE paint ALTER COLUMN shelf TYPE bigint;
ALTER TABLE paint DROP CONSTRAINT paint_held, ADD CONSTRAINT paint_held UNIQUE (tint, shelf);
ALTER TABLE paint ALTER COLUMN shelf TYPE bigint;

CREATE TYPE mark;
CREATE FUNCTION mark_in(cstring) RETURNS mark LANGUAGE internal IMMUTABLE STRICT AS 'int4in';
CREATE FUNCTION mark_out(mark) RETURNS cstring LANGUAGE internal IMMUTABLE STRICT AS 'int4out';
CREATE TYPE mark (INPUT = mark_in, OUTPUT = mark_out, LIKE = integer);
CREATE CAST (integer AS mark) WITHOUT FUNCTION AS ASSIGNMENT;
CREATE CAST (mark AS integer) WITHOUT FUNCTION AS IMPLICIT;
CREATE TABLE tile (id integer PRIMARY KEY, mark integer, hashed integer, spread integer, word text, indexed integer, kept integer, taken integer, CONSTRAINT tile_mark UNIQUE (mark), CONSTRAINT tile_hashed EXCLUDE USING hash (hashed WITH =), CONSTRAINT tile_spread EXCLUDE ((coalesce(spread, spread)) WITH =), CONSTRAINT tile_word EXCLUDE (word WITH =), CONSTRAINT tile_kept UNIQUE (kept));
ALTER TABLE tile ADD CONSTRAINT tile_id UNIQUE (id);
CREATE UNIQUE INDEX tile_indexed ON tile ((coalesce(indexed, indexed)));
CREATE INDEX tile_beside ON tile (kept);
CREATE UNIQUE INDEX tile_free ON tile (taken);
INSERT INTO tile VALUES (1, 1, 1, 1, '1', 1, 1);
SELECT rowbranch.enable('tile');
CREATE FUNCTION is_same_word(a varchar, b varchar) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'texteq';
CREATE FUNCTION order_of_words(a varchar, b varchar) RETURNS integer LANGUAGE internal IMMUTABLE STRICT AS 'bttextcmp';
CREATE OPERATOR = (LEFTARG = varchar, RIGHTARG = varchar, FUNCTION = is_same_word, COMMUTATOR = =);
CREATE OPERATOR CLASS words DEFAULT FOR TYPE varchar USING btree AS OPERATOR 3 =, FUNCTION 1 order_of_words(varchar, varchar);
ALTER TABLE tile ALTER COLUMN mark TYPE mark;
ALTER TABLE tile ALTER COLUMN hashed TYPE xid USING hashed::text::xid;
ALTER TABLE tile ALTER COLUMN spread TYPE shelf;
ALTER TABLE tile ALTER COLUMN word TYPE varchar;
ALTER TABLE tile ALTER COLUMN indexed TYPE shelf;
ALTER TABLE tile ALTER COLUMN kept TYPE shelf, ALTER COLUMN mark TYPE mark;
SET rowbranch.branch = 'taker';
INSERT INTO tile (id, mark) VALUES (2, 1);
INSERT INTO tile (id, hashed) VALUES (2, 1);
INSERT INTO tile (id, spread) VALUES (2, 1);
INSERT INTO tile (id, word) VALUES (2, '1');
INSERT INTO tile (id, indexed) VALUES (2, 1);
RESET rowbranch.branch;
ALTER TABLE tile ALTER COLUMN id TYPE bigint;
ALTER TABLE tile ALTER COLUMN kept TYPE shelf;
ALTER TABLE tile ADD CONSTRAINT tile_taken UNIQUE USING INDEX tile_free, ALTER COLUMN taken TYPE shelf;
ALTER TABLE tile DROP CONSTRAINT tile_spread, ALTER COLUMN spread TYPE shelf;
SET rowbranch.branch = 'taker';
INSERT INTO tile (id, kept) VALUES (2, 1);
RESET rowbranch.branch;

CREATE FUNCTION behind_an_alter() RETURNS event_trigger LANGUAGE plpgsql AS $$
DECLARE
    behind text := current_setting('held.behind', true);
BEGIN
    PERFORM set_config('held.behind', '', false);
    EXECUTE coalesce(behind, '');
END
$$;
CREATE EVENT TRIGGER behind_an_alter ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION behind_an_alter();
SET held.behind = 'ALTER INDEX tile_kept RENAME TO tile_named';
ALTER TABLE tile ALTER COLUMN kept TYPE integer;
SET held.behind = 'ALTER INDEX tile_indexed RENAME TO tile_lost; CREATE UNIQUE INDEX tile_indexed ON tile (taken)';
ALTER TABLE tile ALTER COLUMN indexed TYPE shelf;
SET held.behind = 'ALTER TABLE tile ALTER COLUMN hashed TYPE xid USING hashed::text::xid';
ALTER TABLE tile ALTER COLUMN hashed TYPE bigint;
SET held.behind = 'SET held.behind = ''ALTER TABLE tile ALTER COLUMN hashed TYPE xid USING hashed::text::xid''; ALTER TABLE tile ADD CHECK (id > 0)';
ALTER TABLE tile ALTER COLUMN hashed TYPE bigint;
SET rowbranch.branch = 'taker';
INSERT INTO tile (id, kept) VALUES (2, 1);
INSERT INTO tile (id, indexed) VALUES (2, 1);
INSERT INTO tile (id, hashed) VALUES (2, 1);
RESET rowbranch.branch;
SET held.behind = 'DROP INDEX tile_indexed';
ALTER TABLE tile ALTER COLUMN indexed TYPE bigint;
ALTER EVENT TRIGGER behind_an_alter RENAME TO then_behind_an_alter;
BEGIN;
SET LOCAL client_min_messages = error;
SET held.behind = 'DROP EXTENSION pg_rowbranch CASCADE';
ALTER TABLE tile ALTER COLUMN kept TYPE shelf;
SELECT count(*) FROM pg_extension WHERE extname = 'pg_rowbranch';
ROLLBACK;
DROP EVENT TRIGGER then_behind_an_alter;
CREATE TABLE paving (spread integer);
CREATE TABLE path (id integer PRIMARY KEY, CONSTRAINT path_spread UNIQUE (spread)) INHERITS (paving);
CREATE TABLE plain.path (id integer PRIMARY KEY, CONSTRAINT path_spread EXCLUDE ((coalesce(spread, spread)) WITH =)) INHERITS (paving);
SELECT rowbranch.enable('path'), rowbranch.enable('plain.path');
ALTER TABLE paving ALTER COLUMN spread TYPE shelf;
SET track_functions = 'all';
BEGIN;
SELECT rowbranch.what_copies_are_lost_to(ARRAY['tile_mark'::regclass, 'tile_hashed', 'tile_taken', '-']);
SELECT calls FROM pg_stat_xact_user_functions WHERE funcname = 'copies_wanted';
COMMIT;
RESET track_functions;
SET client_min_messages = error;
REINDEX SCHEMA CONCURRENTLY held;
RESET client_min_messages;

SELECT rowbranch.drop_branch('under'), rowbranch.drop_branch('b'), rowbranch.drop_branch('at_once'), rowbranch.drop_branch('taker');

BEGIN ISOLATION LEVEL REPEATABLE READ;
ALTER TABLE bags ALTER COLUMN v16 TYPE integer[];
COMMIT;
ALTER TYPE row_of_bags ALTER ATTRIBUTE v16 TYPE bigint[] CASCADE;
SELECT rowbranch.create_branch('widths');
SET rowbranch.branch = 'widths';
INSERT INTO wide (id, place) VALUES (3, 3);
INSERT INTO typed (id) VALUES (2);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('widths');
ALTER TABLE stain ALTER COLUMN shelf TYPE bigint;

\setenv PGDATABASE :DBNAME
CREATE TABLE public.enabled_since (id integer PRIMARY KEY, place integer UNIQUE DEFERRABLE INITIALLY DEFERRED);
INSERT INTO public.enabled_since VALUES (1, 1), (2, 2);
SELECT rowbranch.create_branch('from_before');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM pass;
\! psql -X -q -At -c "SELECT rowbranch.enable('public.enabled_since')"
SET LOCAL rowbranch.branch = 'from_before';
UPDATE public.enabled_since SET place = 3 - place;
SET CONSTRAINTS ALL IMMEDIATE;
SELECT * FROM public.enabled_since ORDER BY id;
INSERT INTO public.enabled_since VALUES (3, 1);
COMMIT;
SELECT rowbranch.drop_branch('from_before');
DROP TABLE public.enabled_since;
DROP SCHEMA held, plain CASCADE;
DROP DOMAIN public.coat, public.paint;
DROP TYPE public.shade, public.pair;
DROP OWNED BY regress_rb_sitter;
DROP ROLE regress_rb_sitter;
