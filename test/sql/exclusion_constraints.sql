\set VERBOSITY terse
\setenv PGDATABASE :DBNAME
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, room integer, during int4range, held boolean DEFAULT true, badge text, span int4range, seat integer, shift int4range,'
              ' CONSTRAINT %1$s_apart EXCLUDE USING gist (during WITH &&) WHERE (held), CONSTRAINT %1$s_one_room EXCLUDE USING btree (room WITH =),'
              ' CONSTRAINT %1$s_one_badge EXCLUDE USING hash (badge WITH =), CONSTRAINT %1$s_spans EXCLUDE USING spgist (span WITH &&),'
              ' CONSTRAINT %1$s_seated EXCLUDE USING gist (int4range(seat, seat, ''[]'') WITH =, shift WITH &&));'
              ' INSERT INTO %1$s SELECT n, n, int4range(n * 10, n * 10 + 5), true, ''badge '' || n, int4range(n * 10, n * 10 + 5), 1, int4range(n * 10, n * 10 + 5) FROM generate_series(1, 9) AS n', t)
  FROM unnest(ARRAY['booked', 'plain_booked']) AS t \gexec
CREATE FUNCTION tried(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    detail text;
    named text;
    of_table text;
    of_schema text;
    rows_written bigint;
BEGIN
    EXECUTE statement;
    GET DIAGNOSTICS rows_written = ROW_COUNT;
    RETURN format('%s written', rows_written);
EXCEPTION WHEN exclusion_violation THEN
    GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, named = CONSTRAINT_NAME, of_table = TABLE_NAME, of_schema = SCHEMA_NAME;
    RETURN concat_ws(' / ', SQLERRM, nullif(detail, ''), nullif(named, ''), of_schema || '.' || of_table);
END
$$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE sql AS $$
    SELECT replace(tried(format(statement, 'plain_booked')), 'plain_booked', 'booked') = on_the_branch.outcome, on_the_branch.outcome
      FROM (SELECT tried(format(statement, 'booked'))) AS on_the_branch(outcome)
$$;
CREATE FUNCTION held_beside(tbl regclass) RETURNS TABLE (holds text) LANGUAGE sql AS $$
    SELECT pg_get_constraintdef(c.oid)
      FROM pg_constraint c
     WHERE c.conrelid = ('rowbranch_storage.layer_' || tbl::oid)::regclass AND c.contype = 'x'
     ORDER BY 1
$$;
SELECT rowbranch.enable('booked');
SELECT * FROM held_beside('booked');
SELECT rowbranch.create_branch('booking'), rowbranch.create_branch('beside');
SET rowbranch.branch = 'booking';
SELECT * FROM on_both('INSERT INTO %s VALUES (10, 10, ''[12,13)'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (10, 10, ''[12,13)'', false)');
SELECT * FROM on_both('INSERT INTO %s VALUES (11, 11, ''[200,210)'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (12, 12, ''[205,206)'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (12, 12, ''[205,206)'', false), (13, 13, ''[205,206)'', false), (14, NULL, NULL, true), (15, NULL, NULL, true)');
SELECT * FROM on_both('UPDATE %s SET held = true WHERE id = 12');
SELECT * FROM on_both('UPDATE %s SET held = true WHERE id = 10');
SELECT * FROM on_both('INSERT INTO %s (id, room) VALUES (16, 3)');
SELECT * FROM on_both('INSERT INTO %s (id, room) VALUES (16, 11)');
SELECT * FROM on_both('INSERT INTO %s (id, badge) VALUES (16, ''badge 3'')');
SELECT * FROM on_both('INSERT INTO %s (id, badge) VALUES (16, ''new''), (17, ''new'')');
SELECT * FROM on_both('INSERT INTO %s (id, span) VALUES (16, ''[31,32)'')');
SELECT * FROM on_both('INSERT INTO %s (id, span) VALUES (16, ''[300,310)''), (17, ''[309,311)'')');
SELECT * FROM on_both('INSERT INTO %s (id, seat, shift) VALUES (16, 1, ''[31,32)'')');
SELECT * FROM on_both('INSERT INTO %s (id, seat, shift) VALUES (16, 2, ''[31,32)'')');
SELECT * FROM on_both('INSERT INTO %s (id, seat, shift) VALUES (17, 2, ''[30,40)'')');
SELECT * FROM on_both('UPDATE %s SET during = ''[18,22)'' WHERE id = 1');
SELECT * FROM on_both('DELETE FROM %s WHERE id = 2');
SELECT * FROM on_both('UPDATE %s SET during = ''[18,22)'' WHERE id = 1');
SELECT * FROM on_both('INSERT INTO %s (id, during) VALUES (18, ''[10,12)'')');
SELECT * FROM on_both('DELETE FROM %s WHERE id = 18');
SELECT * FROM on_both('INSERT INTO %s (id, during) VALUES (18, ''[11,12)'')');
SELECT * FROM on_both('UPDATE %s SET id = 40 WHERE id = 4');
SELECT * FROM on_both('UPDATE %s SET during = during WHERE id > 2');
SELECT * FROM on_both('INSERT INTO %s (id, during) VALUES (50, ''[51,52)'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %s (id, during) VALUES (50, ''[11,12)'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %s (id, during) VALUES (5, ''[61,62)'') ON CONFLICT (id) DO UPDATE SET during = excluded.during');
SELECT * FROM on_both('INSERT INTO %1$s (id, during) VALUES (50, ''[51,52)'') ON CONFLICT ON CONSTRAINT %1$s_apart DO NOTHING');
SELECT * FROM on_both('MERGE INTO %s t USING (VALUES (3), (51)) AS s(id) ON t.id = s.id WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT (id, during) VALUES (s.id, ''[62,63)'')');
(TABLE booked EXCEPT TABLE plain_booked) UNION ALL (TABLE plain_booked EXCEPT TABLE booked);

SET rowbranch.branch = 'beside';
INSERT INTO booked (id, room, during, badge) VALUES (19, 11, '[200,210)', 'new');
SELECT rowbranch.create_branch('under', 'beside');
SET rowbranch.branch = 'under';
SELECT tried('INSERT INTO booked (id, during) VALUES (12, ''[201,202)'')');
INSERT INTO booked (id, during) VALUES (12, '[400,410)');
SET rowbranch.branch = 'beside';
INSERT INTO booked (id, during) VALUES (13, '[405,406)');
SET rowbranch.branch = 'under';
SELECT tried('SELECT rowbranch.merge_from(''beside'')');
RESET rowbranch.branch;
SELECT tried('SELECT rowbranch.merge(''under'')');
SELECT rowbranch.merge('booking');
(TABLE booked EXCEPT TABLE plain_booked) UNION ALL (TABLE plain_booked EXCEPT TABLE booked);
SELECT tried('SELECT rowbranch.merge(''beside'')');

CREATE ROLE regress_rb_booking;
GRANT INSERT ON booked TO regress_rb_booking;
SET ROLE regress_rb_booking;
SET rowbranch.branch = 'beside';
SELECT tried('INSERT INTO booked (id, during) VALUES (60, ''[31,32)'')');
SELECT tried('INSERT INTO booked (id, during) VALUES (60, ''[201,202)'')');
RESET ROLE;
RESET rowbranch.branch;

CREATE TABLE late (id integer PRIMARY KEY, during int4range);
INSERT INTO late VALUES (1, '[1,5)'), (2, '[7,9)');
CREATE TABLE hosts (id integer PRIMARY KEY, host inet);
INSERT INTO hosts VALUES (1, '10.0.0.1');
SELECT rowbranch.enable('late'), rowbranch.enable('hosts'), rowbranch.create_branch('latest');
SET rowbranch.branch = 'latest';
INSERT INTO late VALUES (3, '[4,6)');
INSERT INTO hosts VALUES (2, '10.0.0.1');
RESET rowbranch.branch;
SELECT tried('ALTER TABLE late ADD CONSTRAINT late_apart EXCLUDE USING gist (during WITH &&)');
SELECT tried('ALTER TABLE hosts ADD CONSTRAINT one_of_each EXCLUDE (host WITH =)');
ALTER TABLE hosts ADD CONSTRAINT one_of_each EXCLUDE (host WITH =) WHERE (id <> 2);
SET rowbranch.branch = 'latest';
SELECT tried('INSERT INTO hosts VALUES (3, ''10.0.0.1'')');
RESET rowbranch.branch;
ALTER TABLE late ADD CONSTRAINT late_apart EXCLUDE USING gist (during WITH &&) WHERE (id < 3);
SELECT * FROM held_beside('late');
ALTER TABLE late RENAME CONSTRAINT late_apart TO renamed_apart;
SET rowbranch.branch = 'latest';
SELECT tried('UPDATE late SET during = ''[8,10)'' WHERE id = 1');
SELECT tried('INSERT INTO late VALUES (0, ''[2,3)'')');
DELETE FROM late WHERE id = 1;
INSERT INTO late VALUES (0, '[2,3)');
SELECT tried('INSERT INTO late VALUES (-1, ''[2,3)'')');
RESET rowbranch.branch;
ALTER TABLE late DROP CONSTRAINT renamed_apart;
SELECT * FROM held_beside('late');
SET rowbranch.branch = 'latest';
SELECT tried('INSERT INTO late VALUES (-1, ''[2,3)'')');
RESET rowbranch.branch;

CREATE TABLE wide (id integer PRIMARY KEY, during int4range, CONSTRAINT wide_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO wide SELECT n, int4range(n * 10, n * 10 + 5) FROM generate_series(1, 5000) AS n;
VACUUM ANALYZE wide;
SELECT rowbranch.enable('wide');
CREATE FUNCTION reads_the_index(statement text) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    plan text;
BEGIN
    EXECUTE 'EXPLAIN (COSTS OFF, FORMAT JSON) ' || statement INTO plan;
    RETURN plan LIKE '%"Index Name": "wide_apart"%';
END
$$;
SET rowbranch.branch = 'latest';
SELECT reads_the_index('INSERT INTO wide VALUES (0, ''[7,8)'')');
RESET rowbranch.branch;
ALTER TABLE wide DROP CONSTRAINT wide_apart, ADD CONSTRAINT wide_apart EXCLUDE USING gist (during WITH =);
SELECT * FROM held_beside('wide');

CREATE TABLE half (id integer PRIMARY KEY, during int4range, held integer, CONSTRAINT half_apart EXCLUDE USING gist (during WITH &&) WHERE (held > 0));
SELECT rowbranch.enable('half');
ALTER TABLE half DROP COLUMN held CASCADE;
SELECT count(*) FROM held_beside('half');

CREATE TYPE mood AS ENUM ('calm', 'cross');
CREATE TABLE moods (id integer PRIMARY KEY, felt mood, n integer, EXCLUDE USING hash (felt WITH =), CONSTRAINT later EXCLUDE USING btree (n WITH =) DEFERRABLE);
SELECT rowbranch.enable('moods');
SELECT * FROM held_beside('moods');
CREATE FUNCTION mood_number(mood) RETURNS integer LANGUAGE sql IMMUTABLE AS 'SELECT 1';
CREATE CAST (mood AS integer) WITH FUNCTION mood_number(mood) AS IMPLICIT;
INSERT INTO moods VALUES (1, 'calm', 1);
SELECT rowbranch.create_branch('moody');
SET rowbranch.branch = 'moody';
INSERT INTO moods VALUES (2, 'cross', 1);
SELECT tried('INSERT INTO moods VALUES (3, ''calm'', 1)');
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('moody');

CREATE TYPE hours AS RANGE (subtype = time);
CREATE OPERATOR CLASS apart_ops FOR TYPE int4range USING gist AS OPERATOR 3 &&(anyrange, anyrange),
  FUNCTION 1 range_gist_consistent(internal, anyrange, smallint, oid, internal), FUNCTION 2 range_gist_union(internal, internal),
  FUNCTION 5 range_gist_penalty(internal, internal, internal), FUNCTION 6 range_gist_picksplit(internal, internal), FUNCTION 7 range_gist_same(anyrange, anyrange, internal);
CREATE TABLE shifts (id integer PRIMARY KEY, during hours CONSTRAINT shifts_once UNIQUE, CONSTRAINT shifts_apart EXCLUDE USING gist (during WITH &&));
CREATE TABLE stays (id integer PRIMARY KEY, during int4range, CONSTRAINT stays_apart EXCLUDE USING gist (during apart_ops WITH &&));
INSERT INTO shifts VALUES (1, '[08:00,12:00)');
INSERT INTO stays VALUES (1, '[1,5)');
SELECT rowbranch.enable('shifts'), rowbranch.enable('stays');
SELECT * FROM held_beside('shifts') UNION ALL SELECT * FROM held_beside('stays');
SET rowbranch.branch = 'latest';
INSERT INTO shifts VALUES (2, '[09:00,10:00)') ON CONFLICT ON CONSTRAINT shifts_apart DO NOTHING;
RESET rowbranch.branch;
ALTER EXTENSION plpgsql ADD TYPE hours;
ALTER EXTENSION plpgsql ADD OPERATOR CLASS apart_ops USING gist;
ALTER TABLE shifts ADD COLUMN note text;
ALTER TABLE stays ADD COLUMN note text;
SELECT * FROM held_beside('shifts') UNION ALL SELECT * FROM held_beside('stays');
SELECT rowbranch.create_branch('extended');
SET rowbranch.branch = 'extended';
SELECT tried('INSERT INTO shifts VALUES (2, ''[09:00,10:00)'')');
SELECT tried('INSERT INTO stays VALUES (2, ''[4,6)'')');
INSERT INTO stays VALUES (2, '[5,6)');
SELECT tried('INSERT INTO stays VALUES (3, ''[5,9)'')');
INSERT INTO shifts VALUES (2, '[13:00,14:00)') ON CONFLICT ON CONSTRAINT shifts_once DO NOTHING;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('extended');
SELECT rowbranch.drop_branch('under');
SELECT rowbranch.drop_branch('beside'), rowbranch.drop_branch('booking'), rowbranch.drop_branch('latest');

CREATE TABLE hidden (id integer PRIMARY KEY, code integer CONSTRAINT hidden_code UNIQUE, during int4range, shown boolean, CONSTRAINT hidden_apart EXCLUDE USING gist (during WITH &&));
CREATE TABLE plain_hidden (LIKE hidden INCLUDING ALL);
ALTER TABLE hidden OWNER TO regress_rb_booking;
ALTER TABLE plain_hidden OWNER TO regress_rb_booking;
SELECT rowbranch.enable('hidden'), rowbranch.create_branch('behind');
ALTER TABLE hidden ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE plain_hidden ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
CREATE POLICY shown ON hidden USING (shown) WITH CHECK (true);
CREATE POLICY shown ON plain_hidden USING (shown) WITH CHECK (true);
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_booking;
SET rowbranch.branch = 'behind';
SET ROLE regress_rb_booking;
\set VERBOSITY default
INSERT INTO plain_hidden VALUES (1, 777, '[300,350)', false);
INSERT INTO hidden VALUES (1, 777, '[300,350)', false);
INSERT INTO plain_hidden VALUES (2, 1, '[310,311)', true);
INSERT INTO hidden VALUES (2, 1, '[310,311)', true);
INSERT INTO plain_hidden VALUES (2, 777, '[1,2)', true);
INSERT INTO hidden VALUES (2, 777, '[1,2)', true);
RESET ROLE;
INSERT INTO hidden VALUES (2, 1, '[310,311)', true);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('behind');
DROP TABLE hidden, plain_hidden;
REVOKE USAGE ON SCHEMA rowbranch FROM regress_rb_booking;
CREATE TABLE packed (id integer PRIMARY KEY, code integer CONSTRAINT packed_code UNIQUE, during int4range, CONSTRAINT packed_apart EXCLUDE USING gist (during WITH &&));
INSERT INTO packed VALUES (1, 1, '[1,2)');
SELECT rowbranch.enable('packed'), rowbranch.create_branch('packing');
SET rowbranch.branch = 'packing';
INSERT INTO packed VALUES (6, 6, '[6,7)');
ALTER INDEX packed_code SET (fillfactor = 60);
ALTER INDEX packed_apart SET (fillfactor = 60);
INSERT INTO packed VALUES (7, 6, '[8,9)') ON CONFLICT (code) DO UPDATE SET during = '[4,5)' RETURNING *;
INSERT INTO packed VALUES (7, 7, '[1,9)') ON CONFLICT ON CONSTRAINT packed_apart DO NOTHING;
INSERT INTO packed VALUES (7, 6, '[8,9)');
INSERT INTO packed VALUES (7, 7, '[4,9)');
SET quote_all_identifiers = on;
INSERT INTO packed VALUES (7, 6, '[8,9)');
INSERT INTO packed VALUES (7, 7, '[4,9)');
RESET quote_all_identifiers;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('packing');
DROP TABLE packed;
ALTER EXTENSION plpgsql DROP OPERATOR CLASS apart_ops USING gist;
ALTER EXTENSION plpgsql DROP TYPE hours;
DROP TABLE booked, plain_booked, late, hosts, wide, half, moods, shifts, stays;
DROP OPERATOR FAMILY apart_ops USING gist;
DROP TYPE hours;
DROP CAST (mood AS integer);
DROP FUNCTION mood_number;
DROP TYPE mood;
DROP FUNCTION tried, on_both, held_beside, reads_the_index;
DROP ROLE regress_rb_booking;
\set VERBOSITY default
