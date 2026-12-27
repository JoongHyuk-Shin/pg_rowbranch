\set VERBOSITY terse
\set ECHO none
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
\set ECHO all
CREATE FUNCTION touched() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.note := 'touched'; RETURN NEW; END $$;
CREATE FUNCTION is_above_zero(integer) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN COMMENT ON TABLE public.aim IS 'a DDL command in another'; RETURN $1 > 0; END $$;
CREATE TYPE kind AS (id integer, size integer);
CREATE DOMAIN small AS integer;
CREATE TABLE aim (id integer PRIMARY KEY);
CREATE TABLE of_ranges (LIKE aim) PARTITION BY RANGE (id);
CREATE FUNCTION run(statement text) RETURNS boolean LANGUAGE plpgsql AS $$ BEGIN EXECUTE statement; RETURN true; END $$;
CREATE TABLE typed OF kind (PRIMARY KEY (id));
CREATE TABLE held (id integer PRIMARY KEY, v integer DEFAULT 0, w integer DEFAULT 0, during int4range, aim integer, near small, note text, twice integer GENERATED ALWAYS AS (v * 2) VIRTUAL);
INSERT INTO aim VALUES (1), (2);
INSERT INTO typed VALUES (1, 1);
INSERT INTO held VALUES (1, 1, 10, '[1,2)', 1, 1), (2, 2, 20, '[2,3)', 2, 2), (3, 3, 30, '[3,4)', NULL, 3);
SELECT rowbranch.enable('aim'), rowbranch.enable('typed'), rowbranch.enable('held');

CREATE TABLE members (n integer GENERATED ALWAYS AS IDENTITY, member text, change text, written text, before text DEFAULT 'SELECT');
INSERT INTO members (member, change, written) VALUES
    ('CHECK', $$ALTER TABLE held ADD CONSTRAINT c CHECK (v > 0)$$, $$UPDATE held SET v = -1 WHERE id = 2$$),
    ('CHECK of a domain', $$ALTER DOMAIN small ADD CONSTRAINT c CHECK (VALUE > 0)$$, $$UPDATE held SET near = -1 WHERE id = 2$$),
    ('NOT NULL', $$ALTER TABLE held ALTER v SET NOT NULL$$, $$UPDATE held SET v = NULL WHERE id = 2$$),
    ('UNIQUE', $$ALTER TABLE held ADD CONSTRAINT u UNIQUE (v)$$, $$INSERT INTO held (id, v) VALUES (8, 77), (9, 77)$$),
    ('UNIQUE DEFERRABLE', $$ALTER TABLE held ADD CONSTRAINT u UNIQUE (v) DEFERRABLE INITIALLY DEFERRED$$, $$INSERT INTO held (id, v) VALUES (8, 77), (9, 77)$$),
    ('unique index, partial', $$CREATE UNIQUE INDEX u ON held (note) WHERE v > 0$$, $$INSERT INTO held (id, v, note) VALUES (8, 1, 'x'), (9, 1, 'x')$$),
    ('EXCLUDE', $$ALTER TABLE held ADD CONSTRAINT x EXCLUDE USING gist (during WITH &&)$$, $$INSERT INTO held (id, during) VALUES (8, '[7,9)'), (9, '[8,10)')$$),
    ('foreign key of the table', $$ALTER TABLE held ADD CONSTRAINT f FOREIGN KEY (aim) REFERENCES aim$$, $$UPDATE held SET aim = 99 WHERE id = 2$$),
    ('foreign key to the table', $$ALTER TABLE held ADD CONSTRAINT f FOREIGN KEY (aim) REFERENCES aim$$, $$DELETE FROM aim WHERE id = 2$$),
    ('trigger', $$CREATE TRIGGER t BEFORE UPDATE ON held FOR EACH ROW EXECUTE FUNCTION touched()$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('column', $$ALTER TABLE held ADD COLUMN late integer DEFAULT 5$$, $$UPDATE held SET late = 6 WHERE id = 2$$),
    ('column with a volatile default', $$ALTER TABLE held ADD COLUMN late serial$$, $$UPDATE held SET late = 60 WHERE id = 2$$),
    ('names of two columns', $$ALTER TABLE held RENAME v TO spare; ALTER TABLE held RENAME w TO v; ALTER TABLE held RENAME spare TO w$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('expression of a virtual column', $$ALTER TABLE held ALTER twice SET EXPRESSION AS (v * 3)$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('type of a column', $$ALTER TABLE held ALTER w TYPE text USING w || '!'$$, $$UPDATE held SET w = 'text' WHERE id = 2$$),
    ('type of a column beside another action', $$ALTER TABLE held ALTER w TYPE text USING w || '!', ALTER v SET DEFAULT 5$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('type of an attribute of a typed table', $$ALTER TYPE kind ALTER ATTRIBUTE size TYPE bigint CASCADE$$, $$UPDATE typed SET size = 7 WHERE id = 1$$),
    ('primary key', $$ALTER TABLE held DROP CONSTRAINT held_pkey, ALTER v SET NOT NULL, ADD PRIMARY KEY (id, v)$$, $$INSERT INTO held (id, v) VALUES (1, 9)$$),
    ('unlogged', $$ALTER TABLE held SET UNLOGGED$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('partition', $$ALTER TABLE of_ranges ATTACH PARTITION aim FOR VALUES FROM (0) TO (9)$$, $$INSERT INTO aim VALUES (3)$$),
    ('child', $$CREATE TABLE child_of_held () INHERITS (held)$$, $$UPDATE held SET v = 7 WHERE id = 2$$),
    ('CLUSTER by a statement that makes a table', $$CREATE TABLE made_by_a_call AS SELECT run('CLUSTER held USING held_pkey')$$, $$UPDATE held SET v = 7 WHERE id = 2$$);
INSERT INTO members (member, change, written)
SELECT kept.member, kept.change, $$UPDATE held SET v = 7 WHERE id = 2$$
  FROM rowbranch.enabled e
 CROSS JOIN LATERAL (VALUES (1, 'layer dropped CASCADE', format('DROP TABLE %s CASCADE', e.layer)),
                            (2, 'layer and history dropped CASCADE', format('DROP TABLE %s, %s, %s CASCADE', e.layer, e.history, e.layer_history))) AS kept(n, member, change)
 WHERE e.relid = 'held'::regclass ORDER BY kept.n;
INSERT INTO members (member, before, change, written)
SELECT made.member || ' dropped', made.change, dropped.change, made.written
  FROM members made
  JOIN (VALUES ('CHECK', 'ALTER TABLE held DROP CONSTRAINT c'), ('UNIQUE', 'ALTER TABLE held DROP CONSTRAINT u'), ('EXCLUDE', 'ALTER TABLE held DROP CONSTRAINT x'),
               ('foreign key of the table', 'ALTER TABLE held DROP CONSTRAINT f'), ('trigger', 'DROP TRIGGER t ON held')) AS dropped(member, change) USING (member)
 ORDER BY made.n;

CREATE FUNCTION outcome_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE statement;
    SET CONSTRAINTS ALL IMMEDIATE;
    RETURN 'taken';
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
END
$$;
CREATE FUNCTION answers(tried members, setting text, afterwards text, is_written_before boolean) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    answered text[];
BEGIN
    EXECUTE tried.before;
    PERFORM rowbranch.create_branch('b');
    PERFORM set_config('rowbranch.branch', 'b', true);
    UPDATE held SET v = 11 WHERE id = 1;
    answered := ARRAY[CASE WHEN is_written_before THEN outcome_of(tried.written) END];
    PERFORM set_config('rowbranch.branch', '', true), set_config('event_triggers', setting, true);
    answered := answered || outcome_of(tried.change);
    PERFORM set_config('event_triggers', 'on', true);
    answered := answered || outcome_of(afterwards);
    PERFORM set_config('rowbranch.branch', 'b', true);
    answered := answered || outcome_of(tried.written);
    answered := answered || ARRAY[(SELECT string_agg(to_jsonb(h)::text, ' ' ORDER BY h.id) FROM held h), (SELECT string_agg(to_jsonb(t)::text, ' ' ORDER BY t.id) FROM typed t)];
    RAISE EXCEPTION USING ERRCODE = 'RBOUT', MESSAGE = answered::text;
EXCEPTION WHEN SQLSTATE 'RBOUT' THEN
    RETURN SQLERRM::text[];
END
$$;

SELECT m.member, off.answered[2] AS change, off.answered[4] AS next_write, behind_the_write.answered[2] AS change_behind_the_write,
       off.answered = answers(m, 'on', 'SELECT', false) AND behind_the_write.answered = answers(m, 'on', 'SELECT', true) AS as_with_the_setting_on
  FROM members m
 CROSS JOIN LATERAL answers(m, 'off', 'SELECT', false) AS off(answered)
 CROSS JOIN LATERAL answers(m, 'off', 'SELECT', true) AS behind_the_write(answered)
 ORDER BY m.n;
SELECT m.member, afterwards.statement AS other_than_with_the_setting_on_after
  FROM members m
 CROSS JOIN (VALUES ('CREATE TABLE made_after (id integer)'), ('ALTER TABLE held ADD COLUMN made_after integer')) AS afterwards(statement)
 WHERE answers(m, 'off', afterwards.statement, false) <> answers(m, 'on', afterwards.statement, false)
 ORDER BY m.n, afterwards.statement;

CREATE FUNCTION runs_of_the_gate(statement text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    runs_before bigint := (SELECT coalesce(sum(calls), 0) FROM pg_stat_xact_user_functions WHERE funcname = 'leave_applied_rows_out');
BEGIN
    EXECUTE statement;
    RETURN (SELECT coalesce(sum(calls), 0) FROM pg_stat_xact_user_functions WHERE funcname = 'leave_applied_rows_out') - runs_before;
END
$$;
SET track_functions = 'all';
BEGIN;
SELECT runs_of_the_gate('COMMENT ON TABLE held IS ''with the setting on''') AS for_a_comment, runs_of_the_gate('CREATE TABLE in_parts (id serial PRIMARY KEY, v integer UNIQUE)') AS for_a_table_in_parts;
SET LOCAL event_triggers = off;
SELECT runs_of_the_gate('COMMENT ON TABLE held IS ''with the setting off''') AS for_a_comment, runs_of_the_gate('CREATE TABLE in_parts_too (id serial PRIMARY KEY, v integer UNIQUE)') AS for_a_table_in_parts;
SELECT setting, runs_of_the_gate('COMMENT ON ROLE pg_monitor IS ''a shared object''') AS for_a_comment, runs_of_the_gate('GRANT SET ON PARAMETER work_mem TO PUBLIC') AS for_a_grant,
       runs_of_the_gate('CREATE TABLE made_beside_a_comment_' || setting || ' AS SELECT is_above_zero(1)') AS for_a_table_and_a_comment_in_it
  FROM unnest(ARRAY['on', 'off']) AS setting, set_config('event_triggers', setting, true);
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
SELECT runs_of_the_gate('COMMENT ON TABLE held IS ''with the gate disabled''') AS for_a_comment;
ROLLBACK;
RESET track_functions;

SELECT rowbranch.create_branch('b');
CREATE FUNCTION tell() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN RAISE WARNING 'an event trigger of the database fired'; END $$;
CREATE EVENT TRIGGER tells ON ddl_command_end EXECUTE FUNCTION tell();
SET event_triggers = off;
CREATE UNIQUE INDEX CONCURRENTLY held_v ON held (v);
BEGIN;
SELECT 1 / 0;
ROLLBACK;
SET rowbranch.branch = 'b';
INSERT INTO held (id, v) VALUES (8, 77);
INSERT INTO held (id, v) VALUES (9, 77);
RESET rowbranch.branch;
DROP EVENT TRIGGER tells;

SELECT current_database() AS home \gset
CREATE DATABASE regress_rb_without_event_triggers;
\c regress_rb_without_event_triggers
SET event_triggers = off;
CREATE EXTENSION pg_rowbranch;
CREATE TABLE made (id integer PRIMARY KEY, v integer);
SELECT rowbranch.enable('made'), rowbranch.create_branch('b');
ALTER TABLE made ADD CHECK (v > 0);
SET rowbranch.branch = 'b';
INSERT INTO made VALUES (1, -1);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('b');
DROP EXTENSION pg_rowbranch CASCADE;
INSERT INTO made VALUES (1, 1);
CREATE TABLE made_after (id integer);
\c :home
DROP DATABASE regress_rb_without_event_triggers;
SET event_triggers = off;
SELECT rowbranch.drop_branch('b');
CREATE TABLE disabled AS SELECT pg_typeof(rowbranch.disable('typed')) AS answered;
DROP TABLE held;
RESET event_triggers;
SELECT rowbranch.disable('aim');
DROP TABLE disabled, typed, of_ranges, aim;
DROP FUNCTION answers(members, text, text, boolean), outcome_of(text), runs_of_the_gate(text), run(text), touched(), tell(), is_above_zero(integer);
DROP TABLE members;
DROP TYPE kind;
DROP DOMAIN small;
