\set VERBOSITY terse
\pset format unaligned
CREATE FUNCTION tried(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    detail text;
    named text;
    of_table text;
    hint text;
    rows_written bigint;
BEGIN
    EXECUTE statement;
    GET DIAGNOSTICS rows_written = ROW_COUNT;
    RETURN format('%s written', rows_written);
EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS detail = PG_EXCEPTION_DETAIL, named = CONSTRAINT_NAME, of_table = TABLE_NAME, hint = PG_EXCEPTION_HINT;
    RETURN concat_ws(' / ', SQLSTATE, SQLERRM, nullif(detail, ''), nullif(named, ''), nullif(of_table, ''), nullif(hint, ''));
END
$$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE sql AS $$
    SELECT replace(tried(replace(statement, '#', 'plain_')), 'plain_', '') = on_the_branch.outcome, on_the_branch.outcome
      FROM (SELECT tried(replace(statement, '#', ''))) AS on_the_branch(outcome)
$$;
CREATE TYPE clock AS RANGE (subtype = time);
CREATE TABLE room (id int4range, during int4range, who text, PRIMARY KEY (id, during WITHOUT OVERLAPS));
CREATE TABLE plain_room (LIKE room INCLUDING ALL);
INSERT INTO room VALUES ('[1,2)', '[1,10)', 'a'), ('[1,2)', '[10,20)', 'b'), ('[2,3)', '[1,5)', 'c'), ('[3,4)', '[1,5)', 'd');
INSERT INTO plain_room TABLE room;
CREATE TABLE shift (id integer PRIMARY KEY, seat int4range, hours clock, CONSTRAINT shift_apart UNIQUE (seat, hours WITHOUT OVERLAPS));
CREATE TABLE plain_shift (id integer PRIMARY KEY, seat int4range, hours clock, CONSTRAINT plain_shift_apart UNIQUE (seat, hours WITHOUT OVERLAPS));
INSERT INTO shift VALUES (1, '[1,2)', '[08:00,12:00)'), (2, '[1,2)', '[12:00,16:00)');
INSERT INTO plain_shift TABLE shift;
SELECT rowbranch.enable('room'), rowbranch.enable('shift');
SELECT rowbranch.create_branch('booking'), rowbranch.create_branch('beside');

SET rowbranch.branch = 'booking';
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[5,12)', 'over an inherited row')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[1,10)', 'at an inherited key')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[30,40)', 'own')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[35,45)', 'over an own row')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[30,40)', 'at an own key')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', 'empty', 'empty')$$);
SELECT * FROM on_both($$UPDATE #room SET during = '[5,11)' WHERE who = 'a'$$);
SELECT * FROM on_both($$UPDATE #room SET during = '[2,9)' WHERE who = 'a'$$);
SELECT * FROM on_both($$UPDATE #room SET during = 'empty' WHERE id = '[1,2)'$$);
SELECT * FROM on_both($$UPDATE #room SET id = '[2,3)' WHERE who IN ('a', 'd')$$);
SELECT * FROM on_both($$DELETE FROM #room WHERE who = 'd'$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[3,4)', '[2,4)', 'where a row was deleted')$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[8,9)', 'x'), ('[1,2)', '[9,10)', 'taken') ON CONFLICT DO NOTHING$$);
SELECT * FROM on_both($$INSERT INTO #room VALUES ('[1,2)', '[12,14)', 'x') ON CONFLICT ON CONSTRAINT #room_pkey DO NOTHING$$);
SELECT * FROM on_both($$MERGE INTO #room t USING (VALUES ('[1,2)'::int4range, '[11,12)'::int4range)) AS s(id, during) ON t.id = s.id AND t.during = s.during
                         WHEN NOT MATCHED THEN INSERT VALUES (s.id, s.during, 'merged')$$);
SELECT * FROM on_both($$INSERT INTO #shift VALUES (3, '[1,2)', '[11:00,13:00)')$$);
SELECT * FROM on_both($$INSERT INTO #shift VALUES (3, '[1,2)', NULL), (4, NULL, '[11:00,13:00)')$$);
SELECT * FROM on_both($$UPDATE #shift SET hours = 'empty' WHERE id = 1$$);
SELECT * FROM on_both($$INSERT INTO #shift VALUES (1, '[1,2)', '[11:00,13:00)') ON CONFLICT (id) DO UPDATE SET hours = excluded.hours$$);
(TABLE room EXCEPT TABLE plain_room) UNION ALL (TABLE plain_room EXCEPT TABLE room);

SET rowbranch.branch = 'beside';
INSERT INTO room VALUES ('[1,2)', '[35,45)', 'beside');
RESET rowbranch.branch;
SELECT rowbranch.create_branch('under', 'beside');
SET rowbranch.branch = 'under';
INSERT INTO room VALUES ('[3,4)', '[60,70)', 'under');
SET rowbranch.branch = 'beside';
INSERT INTO room VALUES ('[3,4)', '[65,75)', 'taken together');
SELECT tried('SELECT rowbranch.merge(''under'')');
SET rowbranch.branch = 'under';
SELECT tried('SELECT rowbranch.merge_from(''beside'')');
DELETE FROM room WHERE who = 'under';
SELECT tried('SELECT rowbranch.merge_from(''beside'')');
RESET rowbranch.branch;
SELECT rowbranch.merge('booking');
(TABLE room EXCEPT TABLE plain_room) UNION ALL (TABLE plain_room EXCEPT TABLE room);
(TABLE shift EXCEPT TABLE plain_shift) UNION ALL (TABLE plain_shift EXCEPT TABLE shift);
SELECT tried('SELECT rowbranch.merge(''beside'')');

CREATE TABLE late (id integer PRIMARY KEY, seat int4range, during int4range);
INSERT INTO late VALUES (1, '[1,2)', '[1,5)'), (2, '[1,2)', '[7,9)');
SELECT rowbranch.enable('late'), rowbranch.create_branch('latest');
SET rowbranch.branch = 'latest';
INSERT INTO late VALUES (3, '[1,2)', '[4,6)');
SELECT tried('ALTER TABLE late ADD CONSTRAINT late_apart UNIQUE (seat, during WITHOUT OVERLAPS)');
UPDATE late SET during = 'empty' WHERE id = 3;
SELECT tried('ALTER TABLE late ADD CONSTRAINT late_apart UNIQUE (seat, during WITHOUT OVERLAPS)');
DELETE FROM late WHERE id = 3;
SELECT tried('ALTER TABLE late ADD CONSTRAINT late_apart UNIQUE (seat, during WITHOUT OVERLAPS)');
SELECT tried('INSERT INTO late VALUES (3, ''[1,2)'', ''[4,6)'')');
RESET rowbranch.branch;

CREATE FUNCTION searches_for_nulls(statement text) RETURNS boolean LANGUAGE plpgsql SET enable_seqscan = off AS $$
DECLARE
    line text;
    plan text := '';
BEGIN
    FOR line IN EXECUTE 'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF) ' || statement LOOP
        plan := plan || line || E'\n';
    END LOOP;
    RETURN plan ~ 'IS NULL\)+\n *Index Searches: [1-9]';
END
$$;
CREATE TABLE desk (id integer PRIMARY KEY, seat int4range, during int4range, CONSTRAINT desk_apart UNIQUE NULLS NOT DISTINCT (seat, during WITHOUT OVERLAPS));
CREATE TABLE plain_desk (id integer PRIMARY KEY, seat int4range, during int4range, CONSTRAINT plain_desk_apart UNIQUE NULLS NOT DISTINCT (seat, during WITHOUT OVERLAPS));
INSERT INTO desk VALUES (1, NULL, '[1,5)'), (2, '[1,2)', NULL);
INSERT INTO plain_desk TABLE desk;
SELECT rowbranch.enable('desk'), rowbranch.create_branch('sitting');
SET rowbranch.branch = 'sitting';
SELECT * FROM on_both($$INSERT INTO #desk VALUES (3, NULL, '[4,6)')$$);
SELECT * FROM on_both($$INSERT INTO #desk VALUES (3, '[1,2)', NULL)$$);
SELECT * FROM on_both($$INSERT INTO #desk VALUES (3, NULL, '[5,6)')$$);
CREATE ROLE regress_desk_writer;
ALTER TABLE desk ENABLE ROW LEVEL SECURITY;
ALTER TABLE plain_desk ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT ON desk, plain_desk TO regress_desk_writer;
CREATE POLICY shown ON desk TO regress_desk_writer USING (id > 2);
CREATE POLICY shown ON plain_desk TO regress_desk_writer USING (id > 2);
SET ROLE regress_desk_writer;
SELECT * FROM on_both($$INSERT INTO #desk VALUES (9, NULL, '[2,3)'), (10, '[3,4)', '[2,3)') ON CONFLICT DO NOTHING$$);
RESET ROLE;
TABLE desk ORDER BY id;
SELECT searches_for_nulls('INSERT INTO desk VALUES (4, ''[2,3)'', ''[1,5)'')') AS for_a_key_without_one,
       searches_for_nulls('INSERT INTO desk VALUES (5, NULL, ''[7,8)'')') AS for_a_key_with_one;
ALTER TABLE desk DROP CONSTRAINT desk_apart;
INSERT INTO desk VALUES (6, NULL, '[2,3)');
SELECT tried('ALTER TABLE desk ADD CONSTRAINT desk_apart UNIQUE NULLS NOT DISTINCT (seat, during WITHOUT OVERLAPS)');
RESET rowbranch.branch;

CREATE TABLE stall (id integer PRIMARY KEY, place int4range, during int4range, note text, CONSTRAINT stall_apart UNIQUE (place, during WITHOUT OVERLAPS));
CREATE TABLE plain_stall (id integer PRIMARY KEY, place int4range, during int4range, note text, CONSTRAINT plain_stall_apart UNIQUE (place, during WITHOUT OVERLAPS));
CREATE INDEX stall_note ON stall (note);
INSERT INTO stall VALUES (1, '[1,2)', '[1,5)', 'inherited'), (2, '[1,2)', '[5,9)', 'inherited');
INSERT INTO plain_stall TABLE stall;
SELECT rowbranch.enable('stall'), rowbranch.create_branch('trading');
CREATE FUNCTION searches_of_the_key(statement text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    copy oid := (SELECT i.indexrelid FROM rowbranch.enabled e JOIN pg_index i ON i.indrelid = e.layer AND i.indisexclusion WHERE e.relid = 'stall'::regclass);
    searches bigint := pg_stat_get_xact_numscans(copy);
BEGIN
    EXECUTE statement;
    RETURN pg_stat_get_xact_numscans(copy) - searches;
END
$$;
SET rowbranch.branch = 'trading';
SELECT searches_of_the_key('UPDATE stall SET note = ''own''') AS for_inherited_rows, searches_of_the_key('UPDATE stall SET note = ''own again''') AS for_own_rows,
       searches_of_the_key('UPDATE stall SET during = ''[1,4)'' WHERE id = 1') > 0 AS for_a_new_period;
UPDATE plain_stall SET during = '[1,4)' WHERE id = 1;
SELECT * FROM on_both($$INSERT INTO #stall VALUES (1, '[1,2)', '[1,4)', 'given'), (3, '[1,2)', '[8,12)', 'given') ON CONFLICT (id) DO UPDATE SET note = 'met'$$);
CREATE FUNCTION trade_longer() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.during := int4range(lower(NEW.during), upper(NEW.during) + 3);
    RETURN NEW;
END
$$;
CREATE TRIGGER trade_longer BEFORE UPDATE ON stall FOR EACH ROW EXECUTE FUNCTION trade_longer();
CREATE TRIGGER trade_longer BEFORE UPDATE ON plain_stall FOR EACH ROW EXECUTE FUNCTION trade_longer();
SELECT * FROM on_both($$UPDATE #stall SET note = 'longer' WHERE id = 1$$);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('trading');
DROP TABLE stall, plain_stall;
DROP FUNCTION searches_of_the_key, trade_longer;

CREATE TABLE bed (id int4range, during int4range, PRIMARY KEY (id, during WITHOUT OVERLAPS));
CREATE TABLE plain_bed (LIKE bed INCLUDING ALL);
CREATE TABLE guest (id integer PRIMARY KEY, bed int4range, during int4range, CONSTRAINT guest_bed FOREIGN KEY (bed, PERIOD during) REFERENCES bed (id, PERIOD during));
CREATE TABLE plain_guest (id integer PRIMARY KEY, bed int4range, during int4range, CONSTRAINT plain_guest_bed FOREIGN KEY (bed, PERIOD during) REFERENCES plain_bed (id, PERIOD during));
INSERT INTO bed VALUES ('[1,2)', '[1,10)'), ('[2,3)', '[1,10)');
INSERT INTO plain_bed TABLE bed;
SELECT rowbranch.enable('bed'), rowbranch.enable('guest'), rowbranch.create_branch('hosting'), rowbranch.create_branch('moving');
SET rowbranch.branch = 'hosting';
SELECT * FROM on_both($$INSERT INTO #bed VALUES ('[1,2)', '[10,20)'), ('[2,3)', '[10,20)')$$);
SELECT * FROM on_both($$INSERT INTO #guest VALUES (1, '[1,2)', '[5,15)')$$);
RESET rowbranch.branch;
SELECT tried('SELECT rowbranch.merge(''hosting'')');
SET rowbranch.branch = 'moving';
SELECT tried('SELECT rowbranch.merge_from(''main'')');
SELECT * FROM on_both($$INSERT INTO #guest VALUES (2, '[2,3)', '[15,25)')$$);
SELECT * FROM on_both($$UPDATE #bed SET during = '[1,8)' WHERE id = '[1,2)' AND during @> 3$$);
SELECT * FROM on_both($$DELETE FROM #bed WHERE id = '[1,2)' AND during @> 12$$);
RESET rowbranch.branch;
SELECT tried('SELECT rowbranch.merge(''moving'')');

CREATE TYPE turn AS RANGE (subtype = int4);
CREATE FUNCTION turns_overlap(turn, turn) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'range_overlaps';
CREATE OPERATOR && (LEFTARG = turn, RIGHTARG = turn, FUNCTION = turns_overlap, COMMUTATOR = &&);
CREATE OPERATOR CLASS turn_ops DEFAULT FOR TYPE turn USING gist AS OPERATOR 3 &&(turn, turn),
  FUNCTION 1 range_gist_consistent(internal, anyrange, smallint, oid, internal), FUNCTION 2 range_gist_union(internal, internal),
  FUNCTION 5 range_gist_penalty(internal, internal, internal), FUNCTION 6 range_gist_picksplit(internal, internal), FUNCTION 7 range_gist_same(anyrange, anyrange, internal),
  FUNCTION 12 ("any", "any") gist_translate_cmptype_common(integer);
CREATE TABLE watch (seat int4range, during turn, PRIMARY KEY (seat, during WITHOUT OVERLAPS));
CREATE TABLE relief (id integer PRIMARY KEY, seat int4range, during turn);
CREATE TABLE swap (id integer PRIMARY KEY, seat int4range, during int4range, UNIQUE (seat, during WITHOUT OVERLAPS) DEFERRABLE);
SELECT tried('SELECT rowbranch.enable(''watch'')');
SELECT rowbranch.enable('relief'), rowbranch.enable('swap');
SELECT tried('ALTER TABLE relief ADD CONSTRAINT relief_apart UNIQUE (seat, during WITHOUT OVERLAPS)');
ALTER EXTENSION plpgsql ADD OPERATOR CLASS turn_ops USING gist;
SELECT tried('SELECT rowbranch.enable(''watch'')');
SELECT tried('ALTER TABLE relief ADD CONSTRAINT relief_apart UNIQUE (seat, during WITHOUT OVERLAPS)');
SELECT e.relid, pg_get_constraintdef(c.oid)
  FROM rowbranch.enabled e
  JOIN pg_constraint c ON c.conrelid = e.layer AND c.contype = 'x'
 WHERE e.relid IN ('watch'::regclass, 'relief'::regclass, 'swap'::regclass)
 ORDER BY e.relid::text;

CREATE TYPE tide AS ENUM ('low', 'high');
CREATE DOMAIN known_tide AS tide;
SELECT format('CREATE FUNCTION %s RETURNS %s LANGUAGE c IMMUTABLE STRICT AS ''rowbranch_test''', signature, returned)
  FROM (VALUES ('every_key_may_match(internal, anyenum, smallint, oid, internal)', 'boolean'), ('first_key_for_all(internal, internal)', 'oid'), ('no_penalty(internal, internal, internal)', 'internal'),
               ('split_in_the_middle(internal, internal)', 'internal'), ('every_key_is_the_same(oid, oid, internal)', 'internal')) AS made(signature, returned) \gexec
CREATE OPERATOR CLASS enum_ops DEFAULT FOR TYPE anyenum USING gist AS OPERATOR 18 =(anyenum, anyenum),
  FUNCTION 1 every_key_may_match(internal, anyenum, smallint, oid, internal), FUNCTION 2 first_key_for_all(internal, internal), FUNCTION 5 no_penalty(internal, internal, internal),
  FUNCTION 6 split_in_the_middle(internal, internal), FUNCTION 7 every_key_is_the_same(oid, oid, internal), FUNCTION 12 ("any", "any") gist_translate_cmptype_common(integer);
ALTER EXTENSION plpgsql ADD OPERATOR CLASS enum_ops USING gist;
SELECT format('CREATE TABLE %1$sberth (id integer PRIMARY KEY, water known_tide, during int4range, CONSTRAINT %1$sberth_apart UNIQUE (water, during WITHOUT OVERLAPS)); INSERT INTO %1$sberth VALUES (1, ''low'', ''[1,5)'');'
              ' CREATE TABLE %1$smooring (id integer PRIMARY KEY, water tide, during int4range, CONSTRAINT %1$smooring_apart UNIQUE NULLS NOT DISTINCT (water, during WITHOUT OVERLAPS)); INSERT INTO %1$smooring VALUES (1, ''low'', ''[1,5)''), (9, NULL, ''[1,5)'')', prefix)
  FROM unnest(ARRAY['', 'plain_']) AS prefix \gexec
CREATE TABLE pier (water tide, during int4range, PRIMARY KEY (water, during WITHOUT OVERLAPS));
SELECT rowbranch.enable('berth'), rowbranch.enable('mooring'), rowbranch.enable('pier'), rowbranch.create_branch('afloat');
SET rowbranch.branch = 'afloat';
SELECT * FROM on_both($$INSERT INTO #berth VALUES (2, 'low', '[4,9)')$$);
SELECT * FROM on_both($$INSERT INTO #berth VALUES (2, 'low', '[5,9)'), (3, 'high', '[4,9)')$$);
SELECT * FROM on_both($$INSERT INTO #berth VALUES (4, 'high', '[8,10)')$$);
SELECT * FROM on_both($$INSERT INTO #mooring VALUES (2, 'high', '[4,9)')$$);
SELECT * FROM on_both($$INSERT INTO #mooring VALUES (3, NULL, '[4,9)')$$);
SELECT * FROM on_both($$ALTER TABLE #mooring ALTER COLUMN water TYPE known_tide$$);
SELECT * FROM on_both($$INSERT INTO #mooring VALUES (3, 'low', '[4,9)')$$);
SELECT * FROM on_both($$INSERT INTO #mooring VALUES (3, 'high', '[8,10)')$$);
RESET rowbranch.branch;
ALTER OPERATOR FAMILY enum_ops USING gist ADD OPERATOR 19 <>(anyenum, anyenum);
CREATE FUNCTION turn_the_tide() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.water := 'high';
    RETURN NEW;
END
$$;
SELECT format('CREATE TABLE %1$sebb (id integer PRIMARY KEY, water tide, CONSTRAINT %1$sebb_alone EXCLUDE USING gist (water WITH <>)); INSERT INTO %1$sebb VALUES (1, ''low'');'
              ' CREATE TRIGGER turn_the_tide BEFORE INSERT ON %1$sebb FOR EACH ROW EXECUTE FUNCTION turn_the_tide()', prefix)
  FROM unnest(ARRAY['', 'plain_']) AS prefix \gexec
SELECT rowbranch.enable('ebb');
CREATE FUNCTION height(tide) RETURNS integer LANGUAGE sql IMMUTABLE AS $$ SELECT CASE $1::text WHEN 'low' THEN 0 ELSE 1 END $$;
CREATE CAST (tide AS integer) WITH FUNCTION height(tide) AS IMPLICIT;
SET rowbranch.branch = 'afloat';
SELECT * FROM on_both($$INSERT INTO #ebb VALUES (2, 'low') ON CONFLICT DO NOTHING$$);
RESET rowbranch.branch;
DROP TABLE ebb, plain_ebb;
DROP FUNCTION turn_the_tide;
DROP CAST (tide AS integer);
DROP FUNCTION height(tide);
SELECT tried('ALTER TABLE pier ALTER COLUMN water TYPE known_tide');

SELECT count(rowbranch.drop_branch(name)) FROM unnest(ARRAY['afloat', 'under', 'beside', 'booking', 'latest', 'sitting', 'hosting', 'moving']) AS name;
SELECT tried('ALTER TABLE pier ALTER COLUMN water TYPE known_tide');
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN ('watch'::regclass, 'relief'::regclass);
DROP TABLE pier, berth, plain_berth, mooring, plain_mooring, watch, relief, swap, guest, plain_guest, bed, plain_bed, desk, plain_desk, late, shift, plain_shift, room, plain_room;
DROP ROLE regress_desk_writer;
ALTER EXTENSION plpgsql DROP OPERATOR CLASS turn_ops USING gist;
ALTER EXTENSION plpgsql DROP OPERATOR CLASS enum_ops USING gist;
DROP OPERATOR FAMILY enum_ops USING gist;
DROP FUNCTION every_key_may_match, first_key_for_all, no_penalty, split_in_the_middle, every_key_is_the_same;
DROP TYPE tide CASCADE;
DROP OPERATOR FAMILY turn_ops USING gist;
DROP OPERATOR && (turn, turn);
DROP FUNCTION turns_overlap;
DROP TYPE turn, clock;
DROP FUNCTION tried, on_both, searches_for_nulls;
