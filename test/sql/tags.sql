\set VERBOSITY terse
\set SHOW_CONTEXT never
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_tags;
\c regress_rb_tags :boot
\setenv PGDATABASE regress_rb_tags
\setenv PGOPTIONS '-c lock_timeout=20s'
CREATE EXTENSION pg_rowbranch;
CREATE TABLE item (id integer PRIMARY KEY, qty integer NOT NULL, note text);
CREATE INDEX item_qty ON item (qty);
INSERT INTO item VALUES (1, 10, 'one'), (2, 20, 'two'), (3, 30, 'three');
SELECT rowbranch.enable('item');
CREATE TABLE pair (a text, b integer, v integer, PRIMARY KEY (a, b));
INSERT INTO pair VALUES ('x', 1, 1), ('X', 1, 2);
SELECT rowbranch.enable('pair');

\echo == a tag, then writes on main, then a second tag, then more writes
SELECT rowbranch.create_tag('v1');
UPDATE item SET qty = 11 WHERE id = 1;
UPDATE item SET qty = 12 WHERE id = 1;
DELETE FROM item WHERE id = 2;
INSERT INTO item VALUES (4, 40, 'four');
UPDATE pair SET v = 10 WHERE a = 'x';
SELECT rowbranch.create_tag('v2');
UPDATE item SET qty = 13 WHERE id = 1;
INSERT INTO item VALUES (2, 21, 'two again');
DELETE FROM item WHERE id = 4;
SELECT name, taken_by = :'boot' AS by_the_role_of_the_session, taken_at <= clock_timestamp() AS in_the_past FROM rowbranch.tags();
SELECT * FROM rowbranch.branches();

\echo == sessions on the tags read what main held then
SET rowbranch.branch = 'v1';
SELECT * FROM item ORDER BY id;
SELECT * FROM item WHERE id = 1;
SELECT count(*) FROM item WHERE qty = 20;
SELECT * FROM pair ORDER BY a COLLATE "C";
SET rowbranch.branch = 'v2';
SELECT * FROM item ORDER BY id;
SELECT * FROM pair ORDER BY a COLLATE "C";
RESET rowbranch.branch;
SELECT * FROM item ORDER BY id;

\echo == the plan of a read on a tag names no layer
SET rowbranch.branch = 'v1';
CREATE FUNCTION pg_temp.plan_of(statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY EXECUTE 'EXPLAIN (COSTS OFF) ' || statement; END $$;
SELECT count(*) FILTER (WHERE line ~ 'layer_') AS lines_naming_a_layer, count(*) FILTER (WHERE line ~ 'hist_') > 0 AS reads_the_history
  FROM pg_temp.plan_of('SELECT * FROM item WHERE id = 1') AS line;

\echo == a session on a tag writes nothing
INSERT INTO item VALUES (9, 90, 'nine');
UPDATE item SET qty = 0 WHERE id = 1;
DELETE FROM item WHERE id = 1;
INSERT INTO item VALUES (1, 0, 'x') ON CONFLICT (id) DO UPDATE SET qty = 0;
INSERT INTO item VALUES (1, 0, 'x') ON CONFLICT (id) DO NOTHING;
MERGE INTO item i USING (VALUES (1)) s(id) ON i.id = s.id WHEN MATCHED THEN UPDATE SET qty = 0;
WITH gone AS (DELETE FROM item WHERE id = 1 RETURNING id) SELECT * FROM gone;
UPDATE item SET id = 7 WHERE id = 1;
COPY item FROM PROGRAM 'echo "8	80	eight"';
TRUNCATE item;
SELECT * FROM item WHERE id = 1 FOR UPDATE;
SELECT * FROM item ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM item ORDER BY id;

\echo == the history of a row: what each tag saw, then the row now
SELECT tag, taken_by = :'boot' AS by_the_role_of_the_session, row_seen FROM rowbranch.history('item', '{"id": 1}');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 2}');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 4}');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 99}');
SELECT tag, row_seen FROM rowbranch.history('pair', '{"a": "x", "b": 1}');
SELECT tag, row_seen FROM rowbranch.history('pair', '{"b": 1, "a": "X"}');
\echo == and it is what the session on the tag reads
SET rowbranch.branch = 'v2';
SELECT to_jsonb(i) FROM item i WHERE id = 1;
RESET rowbranch.branch;

\echo == keys that are not the key
SELECT * FROM rowbranch.history('item', '{"qty": 10}');
SELECT * FROM rowbranch.history('item', '{"id": 1, "qty": 10}');
SELECT * FROM rowbranch.history('item', '[1]');
SELECT * FROM rowbranch.history('item', NULL);
SELECT * FROM rowbranch.history('pair', '{"a": "x"}');
SELECT * FROM rowbranch.history('item', '{"id": "one"}');
CREATE TABLE plain (id integer PRIMARY KEY, bal integer);
SELECT * FROM rowbranch.history('plain', '{"id": 1}');

\echo == a tag is not a branch, and the two share their names
SELECT rowbranch.merge('v1');
SELECT * FROM rowbranch.diff('v1');
SELECT * FROM rowbranch.conflicts('v1');
SELECT rowbranch.drop_branch('v1');
SELECT rowbranch.create_branch('v1');
SELECT rowbranch.create_branch('fix', 'v1');
SELECT rowbranch.create_tag('main');
SELECT rowbranch.create_tag('v1');
SELECT rowbranch.create_tag('');
SELECT rowbranch.create_tag(NULL);
SELECT rowbranch.disable('item');
SELECT rowbranch.create_branch('work');
SELECT rowbranch.create_tag('work');
SELECT rowbranch.drop_tag('work');
SELECT rowbranch.drop_tag('nothing');
SELECT rowbranch.disable('item');
BEGIN;
SELECT rowbranch.create_branch('work again', 'work');
SELECT count(rowbranch.create_branch('later ' || g)) AS branches FROM generate_series(1, 10) g;
\set VERBOSITY default
SELECT rowbranch.disable('item');
\set VERBOSITY terse
ROLLBACK;
SELECT name FROM rowbranch.tags();
SELECT * FROM rowbranch.branches();

\echo == a branch merged after a tag leaves the tag as it was, and the history shows the row of the merge as now
SET rowbranch.branch = 'work';
UPDATE item SET note = 'from work' WHERE id = 3;
INSERT INTO item VALUES (5, 50, 'five');
SELECT rowbranch.create_tag('before work');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 3}');
SET rowbranch.branch = 'before work';
SELECT * FROM item ORDER BY id;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 3}');
RESET rowbranch.branch;
SELECT rowbranch.merge('work');
SELECT rowbranch.create_tag('after work');
UPDATE item SET note = 'after work' WHERE id = 3;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 3}');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 5}');
SET rowbranch.branch = 'before work';
SELECT * FROM item ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('work');
SELECT rowbranch.drop_tag('after work');

\echo == a tag in the middle of a transaction holds what that transaction wrote before it
BEGIN;
UPDATE item SET qty = 101 WHERE id = 3;
SELECT rowbranch.create_tag('mid');
UPDATE item SET qty = 102 WHERE id = 3;
INSERT INTO item VALUES (6, 60, 'six');
SET LOCAL rowbranch.branch = 'mid';
SELECT * FROM item WHERE id IN (3, 6) ORDER BY id;
SET LOCAL rowbranch.branch = 'main';
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 3}') WHERE tag = 'mid' OR tag IS NULL;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 6}') WHERE tag = 'mid' OR tag IS NULL;
COMMIT;
SET rowbranch.branch = 'mid';
SELECT * FROM item WHERE id IN (3, 6) ORDER BY id;
RESET rowbranch.branch;

\echo == a tag undone is gone for the session that read it, and its name made again reads the new moment
BEGIN;
SELECT rowbranch.create_tag('undone');
SET LOCAL rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 3;
ROLLBACK;
SELECT name FROM rowbranch.tags() WHERE name = 'undone';
SET rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 3;
RESET rowbranch.branch;
BEGIN;
SET LOCAL rowbranch.branch = 'main';
SAVEPOINT s;
SELECT rowbranch.create_tag('sp');
SET LOCAL rowbranch.branch = 'sp';
SELECT qty FROM item WHERE id = 3;
ROLLBACK TO s;
UPDATE item SET qty = 103 WHERE id = 3;
SELECT rowbranch.create_tag('sp');
UPDATE item SET qty = 104 WHERE id = 3;
SET LOCAL rowbranch.branch = 'sp';
SELECT qty FROM item WHERE id = 3;
COMMIT;
SET rowbranch.branch = 'sp';
SELECT qty FROM item WHERE id = 3;
RESET rowbranch.branch;

\echo == a dropped tag is gone for the session that read it, and its name made again reads the new moment
PREPARE first_row AS SELECT qty FROM item WHERE id = 1;
SET rowbranch.branch = 'v1';
EXECUTE first_row;
RESET rowbranch.branch;
SELECT count(*) AS pins_before FROM rowbranch.pins \gset
SELECT rowbranch.drop_tag('v1');
SELECT :pins_before - count(*) AS pins_gone FROM rowbranch.pins;
SET rowbranch.branch = 'v1';
EXECUTE first_row;
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_tag('v1');
UPDATE item SET qty = 14 WHERE id = 1;
SET rowbranch.branch = 'v1';
EXECUTE first_row;
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}');

\echo == a session that stays on a tag while another session drops it and makes it again, and then drops it
SET rowbranch.branch = 'v1';
EXECUTE first_row;
\! psql -X -q -At -c "SELECT rowbranch.drop_tag('v1')" -c "SELECT rowbranch.create_tag('v1')" -c "SELECT count(*) FROM rowbranch.tags() WHERE name = 'v1'"
EXECUTE first_row;
\! psql -X -q -At -c "SELECT rowbranch.drop_tag('v1')" -c "SELECT count(*) FROM rowbranch.tags() WHERE name = 'v1'"
EXECUTE first_row;
RESET rowbranch.branch;

\echo == a prepared transaction that made a tag
BEGIN;
SELECT rowbranch.create_tag('two phase');
PREPARE TRANSACTION 'rb_tag';
SELECT name FROM rowbranch.tags() WHERE name = 'two phase';
COMMIT PREPARED 'rb_tag';
UPDATE item SET qty = 15 WHERE id = 1;
SET rowbranch.branch = 'two phase';
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;

\echo == a tag made from a session on a branch is a moment of main, and the history read from a branch or a tag is that of main
SELECT rowbranch.create_branch('side');
SET rowbranch.branch = 'side';
UPDATE item SET qty = 999 WHERE id = 2;
SELECT rowbranch.create_tag('from side');
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 2}') WHERE tag = 'from side' OR tag IS NULL;
SET rowbranch.branch = 'from side';
SELECT qty FROM item WHERE id = 2;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 2}') WHERE tag = 'from side' OR tag IS NULL;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('side');

\echo == what a session on a tag may do: read into a plain table, copy out, read in parallel; and what it may not
SET rowbranch.branch = 'v2';
INSERT INTO plain SELECT id, qty FROM item;
SELECT * FROM plain ORDER BY id;
CREATE TABLE kept AS SELECT * FROM item;
SELECT * FROM kept ORDER BY id;
COPY (SELECT * FROM item ORDER BY id) TO STDOUT;
CREATE TEMP TABLE copied (LIKE item);
SELECT '/tmp/rowbranch_tags_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
\set copy_to_scratch 'cat > ' :scratch
COPY item TO PROGRAM :'copy_to_scratch';
COPY copied FROM :'scratch';
SELECT * FROM copied ORDER BY id;
\! rm -f $ROWBRANCH_SCRATCH
SET debug_parallel_query = on;
SELECT count(*), sum(qty) FROM item;
RESET debug_parallel_query;
INSERT INTO item SELECT id + 10, bal, 'x' FROM plain;
DO $$ BEGIN UPDATE item SET qty = 0; END $$;
BEGIN;
DECLARE held CURSOR FOR SELECT * FROM item ORDER BY id;
FETCH 1 FROM held;
COMMIT;
RESET rowbranch.branch;

\echo == roles: the tag carries the role that made it, and the history asks for SELECT on the table
CREATE ROLE regress_rb_tagger;
CREATE ROLE regress_rb_stranger;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_tagger, regress_rb_stranger;
GRANT EXECUTE ON FUNCTION rowbranch.create_tag(text), rowbranch.drop_tag(text), rowbranch.tags(), rowbranch.history(regclass, jsonb) TO regress_rb_tagger, regress_rb_stranger;
GRANT SELECT ON item TO regress_rb_tagger;
GRANT USAGE ON SCHEMA public TO regress_rb_tagger, regress_rb_stranger;
SET ROLE regress_rb_tagger;
SELECT rowbranch.create_tag('by tagger');
SELECT name, taken_by FROM rowbranch.tags() WHERE name = 'by tagger';
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}') WHERE tag = 'by tagger';
SET rowbranch.branch = 'by tagger';
SELECT qty FROM item WHERE id = 1;
SELECT * FROM pair;
RESET rowbranch.branch;
SET ROLE regress_rb_stranger;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}');
SET rowbranch.branch = 'by tagger';
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;
RESET ROLE;
CREATE ROLE regress_rb_outsider;
SET ROLE regress_rb_outsider;
SELECT rowbranch.create_tag('by outsider');
SELECT * FROM rowbranch.tags();
RESET ROLE;

\echo == row security: the history is refused, the session on the tag reads under the policy
ALTER TABLE item ENABLE ROW LEVEL SECURITY;
CREATE POLICY small ON item FOR SELECT TO regress_rb_tagger USING (qty < 30);
SET ROLE regress_rb_tagger;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}');
SET rowbranch.branch = 'v2';
SELECT * FROM item ORDER BY id;
RESET rowbranch.branch;
RESET ROLE;
DROP POLICY small ON item;
ALTER TABLE item DISABLE ROW LEVEL SECURITY;

\echo == columns and names of every kind
CREATE DOMAIN filled AS integer NOT NULL CHECK (VALUE > 0);
CREATE DOMAIN code AS text CHECK (VALUE ~ '^[a-z]+$');
CREATE SCHEMA "Odd Schema";
CREATE TABLE "Odd Schema"."Odd Table" (
    "Key Col" code,
    "select" integer,
    gone integer,
    needed filled,
    doubled integer GENERATED ALWAYS AS ("select" * 2) STORED,
    plus_one integer GENERATED ALWAYS AS ("select" + 1) VIRTUAL,
    counted integer GENERATED ALWAYS AS IDENTITY,
    PRIMARY KEY ("Key Col"));
INSERT INTO "Odd Schema"."Odd Table" ("Key Col", "select", gone, needed) VALUES ('a', 1, 1, 1), ('b', 2, 2, 2);
SELECT rowbranch.enable('"Odd Schema"."Odd Table"');
SELECT rowbranch.create_tag('odd 1');
UPDATE "Odd Schema"."Odd Table" SET "select" = 10 WHERE "Key Col" = 'a';
ALTER TABLE "Odd Schema"."Odd Table" DROP COLUMN gone;
SELECT rowbranch.create_tag('odd 2');
UPDATE "Odd Schema"."Odd Table" SET "select" = 100 WHERE "Key Col" = 'a';
DELETE FROM "Odd Schema"."Odd Table" WHERE "Key Col" = 'b';
SELECT tag, row_seen FROM rowbranch.history('"Odd Schema"."Odd Table"', '{"Key Col": "a"}') WHERE tag IS NULL OR tag LIKE 'odd%';
SELECT tag, row_seen FROM rowbranch.history('"Odd Schema"."Odd Table"', '{"Key Col": "b"}') WHERE tag IS NULL OR tag LIKE 'odd%';
SELECT tag, row_seen FROM rowbranch.history('"Odd Schema"."Odd Table"', '{"Key Col": "NOT A CODE"}') WHERE tag LIKE 'odd%';
SET rowbranch.branch = 'odd 1';
SELECT * FROM "Odd Schema"."Odd Table" ORDER BY 1;
RESET rowbranch.branch;
CREATE TABLE keyed (
    amount numeric(6,2),
    label text COLLATE "POSIX",
    parts integer[],
    at timestamptz,
    v integer,
    PRIMARY KEY (label, amount, parts, at));
INSERT INTO keyed VALUES (1.5, 'x', '{1,2}', '2026-01-01 00:00+00', 1), (1.5, 'X', '{1,2}', '2026-01-01 00:00+00', 2);
SELECT rowbranch.enable('keyed');
SELECT rowbranch.create_tag('keyed 1');
UPDATE keyed SET v = v + 10;
SET timezone = 'UTC';
SELECT tag, row_seen FROM rowbranch.history('keyed', '{"amount": 1.50, "label": "x", "parts": [1, 2], "at": "2026-01-01T00:00:00+00:00"}') WHERE tag IS NULL OR tag LIKE 'keyed%';
SELECT tag, row_seen FROM rowbranch.history('keyed', '{"amount": "1.5", "label": "X", "parts": "{1,2}", "at": "2026-01-01 09:00+09"}') WHERE tag IS NULL OR tag LIKE 'keyed%';
SELECT tag, row_seen FROM rowbranch.history('keyed', '{"amount": null, "label": "X", "parts": [1, 2], "at": "2026-01-01 09:00+09"}') WHERE tag IS NULL OR tag LIKE 'keyed%';
RESET timezone;
CREATE TABLE carried (id integer, tail text, v integer, PRIMARY KEY (id) INCLUDE (tail));
INSERT INTO carried VALUES (1, 'a', 1);
SELECT rowbranch.enable('carried');
SELECT rowbranch.create_tag('carried 1');
UPDATE carried SET v = 2, tail = 'b';
SELECT tag, row_seen FROM rowbranch.history('carried', '{"id": 1}') WHERE tag IS NULL OR tag LIKE 'carried%';
CREATE TABLE timed (id integer PRIMARY KEY, t text, secret text);
INSERT INTO timed VALUES (1, 'first', 'kept from the reader');
SELECT rowbranch.enable('timed');
SELECT rowbranch.create_tag('timed 1');
UPDATE timed SET t = 'second';
SELECT tag, row_seen FROM rowbranch.history('timed', '{"id": 1}') WHERE tag IS NULL OR tag LIKE 'timed%';
GRANT SELECT (id, t) ON timed TO regress_rb_tagger;
SET ROLE regress_rb_tagger;
SELECT tag, row_seen FROM rowbranch.history('timed', '{"id": 1}') WHERE tag IS NULL OR tag LIKE 'timed%';
RESET ROLE;

\echo == the gate beside tags alone: a change that follows is taken, another key waits for the tags to go
SELECT rowbranch.drop_tag(name) FROM rowbranch.tags() WHERE name NOT IN ('v2', 'keyed 1');
SELECT * FROM rowbranch.branches();
ALTER TABLE item ADD COLUMN memo text;
CREATE INDEX item_memo ON item (memo);
SET rowbranch.branch = 'v2';
SELECT * FROM item ORDER BY id;
RESET rowbranch.branch;
ALTER TABLE item ALTER COLUMN qty TYPE bigint;
ALTER TABLE item ALTER COLUMN id TYPE bigint;
ALTER TABLE item ALTER COLUMN id TYPE numeric;
SELECT rowbranch.disable('item');
SELECT rowbranch.drop_tag('v2');
SELECT rowbranch.drop_tag('keyed 1');
ALTER TABLE item ALTER COLUMN qty TYPE bigint;
ALTER TABLE item ALTER COLUMN id TYPE bigint;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}');
SELECT count(*) AS pins_left FROM rowbranch.pins;

\echo == a tag beside a table changed behind the gate: the tag is made once the table is followed
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TABLE item ADD COLUMN late integer;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT rowbranch.create_tag('caught up');
UPDATE item SET late = 5 WHERE id = 1;
SET rowbranch.branch = 'caught up';
SELECT id, qty, late FROM item WHERE id = 1;
RESET rowbranch.branch;
SELECT tag, row_seen FROM rowbranch.history('item', '{"id": 1}');
SELECT rowbranch.drop_tag('caught up');
SELECT rowbranch.disable('item');
\echo == a table enabled after a tag: what it held at the tag was not kept
CREATE TABLE enabled_late (id integer PRIMARY KEY, v text);
INSERT INTO enabled_late VALUES (1, 'at the tag');
SELECT rowbranch.create_tag('ahead of enable');
UPDATE enabled_late SET v = 'when enabled';
SELECT rowbranch.enable('enabled_late'), rowbranch.create_tag('behind enable');
UPDATE enabled_late SET v = 'now';
SET rowbranch.branch = 'ahead of enable';
SELECT * FROM enabled_late;
SET rowbranch.branch = 'behind enable';
SELECT * FROM enabled_late;
RESET rowbranch.branch;
SELECT tag, row_seen FROM rowbranch.history('enabled_late', '{"id": 1}');
\echo == so are a tag made beside the enabling transaction, and a NULL that only tags ahead of enable had
BEGIN;
CREATE TABLE enabled_later (id integer PRIMARY KEY, v text);
INSERT INTO enabled_later VALUES (1, NULL), (2, NULL);
COMMIT;
SELECT rowbranch.create_tag('ahead of both');
BEGIN;
UPDATE enabled_later SET v = 'when enabled' WHERE id = 1;
SELECT rowbranch.enable('enabled_later');
\! psql -X -q -At -c "SELECT id, v IS NULL FROM enabled_later ORDER BY id" -c "SELECT rowbranch.create_tag('beside enable')"
COMMIT;
UPDATE enabled_later SET v = 'filled' WHERE id = 2;
SELECT rowbranch.create_tag('behind both');
SET rowbranch.branch = 'beside enable';
SELECT * FROM enabled_later;
SET rowbranch.branch = 'behind both';
SELECT * FROM enabled_later ORDER BY id;
RESET rowbranch.branch;
SELECT tag, row_seen FROM rowbranch.history('enabled_later', '{"id": 1}');
ALTER TABLE enabled_later ALTER COLUMN v SET NOT NULL;
SELECT rowbranch.drop_tag(name) FROM rowbranch.tags();
SELECT rowbranch.disable('enabled_late'), rowbranch.disable('enabled_later');

\echo == a tag made above READ COMMITTED goes by the tables that were enabled when its pin was taken, as a branch does
CREATE TABLE enabled_beside (id integer PRIMARY KEY, v text);
CREATE TABLE enabled_again (id integer PRIMARY KEY, v text);
CREATE TABLE enabled_behind (id integer PRIMARY KEY, v text);
INSERT INTO enabled_beside VALUES (1, 'at the tag');
INSERT INTO enabled_again VALUES (1, 'at the tag');
INSERT INTO enabled_behind VALUES (1, 'at the tag');
SELECT rowbranch.enable('enabled_again');
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM enabled_beside;
\! psql -X -q -At -c "SELECT rowbranch.enable('enabled_beside'), rowbranch.disable('enabled_again')"
SELECT rowbranch.create_tag('above'), rowbranch.create_branch('above_too');
COMMIT;
UPDATE enabled_beside SET v = 'now';
UPDATE enabled_again SET v = 'when enabled again';
SELECT rowbranch.enable('enabled_again');
SET rowbranch.branch = 'above';
SELECT * FROM enabled_beside;
SELECT * FROM enabled_again;
SET rowbranch.branch = 'above_too';
SELECT * FROM enabled_beside;
RESET rowbranch.branch;
SELECT rowbranch.pin_reserve();
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) FROM enabled_behind;
\! psql -X -q -At -c "UPDATE enabled_behind SET v = 'when enabled'" -c "SELECT rowbranch.enable('enabled_behind')"
SELECT rowbranch.create_tag('at the snapshot');
COMMIT;
SET rowbranch.branch = 'at the snapshot';
SELECT * FROM enabled_behind;
RESET rowbranch.branch;
SELECT rowbranch.drop_tag(name) FROM rowbranch.tags();
SELECT rowbranch.drop_branch('above_too');
DROP TABLE enabled_beside, enabled_again, enabled_behind;

\echo == a write finds the last record of its row without reading the ones before it
CREATE TABLE rewritten (id integer PRIMARY KEY, v integer);
INSERT INTO rewritten VALUES (1, 0);
SELECT rowbranch.enable('rewritten'), rowbranch.create_branch('rewritten_too');
CREATE FUNCTION pg_temp.write_after_each_pin(branch text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    FOR n IN 1..20 LOOP
        PERFORM rowbranch.create_branch(branch || n, branch);
        UPDATE rewritten SET v = n;
    END LOOP;
END
$$;
CREATE FUNCTION pg_temp.records_read_by_an_update(kept text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    key_index regclass := format('rowbranch_storage.%s_%s_key', kept, 'rewritten'::regclass::oid);
    read_ahead bigint := pg_stat_get_xact_tuples_returned(key_index);
BEGIN
    UPDATE rewritten SET v = v + 1;
    RETURN pg_stat_get_xact_tuples_returned(key_index) - read_ahead;
END
$$;
SELECT pg_temp.write_after_each_pin('main');
SELECT pg_temp.records_read_by_an_update('hist') < 5 AS reads_few_records_of_main;
SET rowbranch.branch = 'rewritten_too';
SELECT pg_temp.write_after_each_pin('rewritten_too');
SELECT pg_temp.records_read_by_an_update('lhist') < 5 AS reads_few_records_of_a_branch;
SELECT v FROM rewritten;
SET rowbranch.branch = 'main7';
SELECT v FROM rewritten;
SET rowbranch.branch = 'rewritten_too7';
SELECT v FROM rewritten;
RESET rowbranch.branch;

\echo == the records of a key of as many columns as a branch can hold
SELECT format('CREATE TABLE widest (%s, v integer, PRIMARY KEY (%s))', string_agg(format('k%s integer DEFAULT 0', n), ', '), string_agg('k' || n, ', '))
  FROM generate_series(1, 31) AS n \gexec
INSERT INTO widest (k1, v) VALUES (1, 0);
SELECT rowbranch.enable('widest'), rowbranch.create_branch('wide');
SET rowbranch.branch = 'wide';
UPDATE widest SET v = 1;
SELECT rowbranch.create_branch('wide_at_1', 'wide');
UPDATE widest SET v = 2;
SELECT rowbranch.create_branch('wide_at_2', 'wide');
UPDATE widest SET v = 3;
SET rowbranch.branch = 'wide_at_1';
SELECT k1, v FROM widest;
SET rowbranch.branch = 'wide_at_2';
SELECT k1, v FROM widest;
RESET rowbranch.branch;

\echo == a table enabled when the index of the records on the key did not keep them in order
CREATE TABLE enabled_before (id integer PRIMARY KEY, v integer);
INSERT INTO enabled_before VALUES (1, 0);
SELECT rowbranch.enable('enabled_before');
CREATE VIEW indexes_of_the_records AS
    SELECT i.indrelid::regclass AS records, i.indexrelid::regclass AS made, c.relname AS named, pg_get_indexdef(i.indexrelid) LIKE '%rb_died_seq DESC%' AS keeps_an_order
      FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
     WHERE i.indrelid IN (SELECT unnest(ARRAY[history, layer_history]) FROM rowbranch.enabled WHERE relid = 'enabled_before'::regclass) AND c.relname LIKE '%\_key';
SELECT count(*), bool_and(keeps_an_order) FROM indexes_of_the_records;
\set ECHO none
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
SELECT format('DROP INDEX %s', made), format('CREATE INDEX %I ON %s (%s)', named, records, CASE WHEN named LIKE 'l%' THEN 'rb_layer, id' ELSE 'id' END) FROM indexes_of_the_records \gexec
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
\set ECHO all
SELECT rowbranch.create_branch('before_0');
UPDATE enabled_before SET v = 1;
SELECT rowbranch.create_branch('before_1');
UPDATE enabled_before SET v = 2;
SELECT rowbranch.create_branch('before_2');
UPDATE enabled_before SET v = 3;
CREATE TABLE made_beside_it (id integer);
SET rowbranch.branch = 'before_1';
SELECT v FROM enabled_before;
SET rowbranch.branch = 'before_2';
SELECT v FROM enabled_before;
RESET rowbranch.branch;
SELECT count(*), bool_or(keeps_an_order) FROM indexes_of_the_records;

\echo == the longest key that a write of an enabled table takes, on main and on a branch
CREATE FUNCTION pg_temp.key_of(bytes integer) RETURNS bytea LANGUAGE sql AS $$
    SELECT substr(string_agg(sha512(format('%s %s', bytes, n)::bytea), '' ORDER BY n), 1, bytes) FROM generate_series(1, 43) AS n
$$;
CREATE TABLE lengthy (id bytea PRIMARY KEY, v integer);
INSERT INTO lengthy SELECT pg_temp.key_of(bytes), 0 FROM unnest('{2680, 2681, 2684, 2685}'::integer[]) AS bytes;
SELECT rowbranch.enable('lengthy'), rowbranch.create_branch('long');
\set VERBOSITY sqlstate
UPDATE lengthy SET v = 1 WHERE length(id) = 2684;
UPDATE lengthy SET v = 1 WHERE length(id) = 2685;
DELETE FROM lengthy WHERE length(id) = 2685;
TRUNCATE lengthy;
SET rowbranch.branch = 'long';
UPDATE lengthy SET v = 2 WHERE length(id) = 2680;
SELECT rowbranch.create_branch('longer', 'long');
UPDATE lengthy SET v = 3 WHERE length(id) = 2680;
UPDATE lengthy SET v = 3 WHERE length(id) = 2681;
SELECT length(id), v FROM lengthy ORDER BY 1;
RESET rowbranch.branch;
SELECT length(id), v FROM lengthy ORDER BY 1;
\set VERBOSITY terse

\echo == in a read only transaction each call that writes is refused as such
BEGIN READ ONLY;
DO $$
DECLARE
    called text;
BEGIN
    FOR called IN SELECT p.proname || '(' || (SELECT string_agg('NULL::' || format_type(given.type, NULL), ', ' ORDER BY given.nth) FROM unnest(p.proargtypes::oid[]) WITH ORDINALITY AS given(type, nth)) || ')' COLLATE "C"
                    FROM pg_proc p
                   WHERE p.pronamespace = 'rowbranch'::regnamespace AND p.prosrc IN ('rowbranch_enable', 'rowbranch_disable', 'rowbranch_call_body')
                   ORDER BY 1 LOOP
        BEGIN
            EXECUTE 'SELECT rowbranch.' || called;
            RAISE NOTICE '% went through', called;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE '%: %', SQLSTATE, SQLERRM;
        END;
    END LOOP;
END
$$;
ROLLBACK;
\c :home :boot
DROP DATABASE regress_rb_tags;
DROP ROLE regress_rb_tagger, regress_rb_stranger, regress_rb_outsider;
