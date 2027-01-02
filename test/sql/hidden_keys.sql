\set VERBOSITY terse
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_hidden_keys;
\c regress_rb_hidden_keys :boot
CREATE EXTENSION pg_rowbranch;
LOAD 'rowbranch_test';

CREATE TABLE ledger (id int PRIMARY KEY, amount int NOT NULL);
INSERT INTO ledger SELECT g, 0 FROM generate_series(1, 20000) g;
SELECT rowbranch.enable('ledger');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
UPDATE ledger SET amount = 1 WHERE id % 400 = 0;
RESET rowbranch.branch;
SELECT layer AS layer_of_ledger FROM rowbranch.enabled WHERE relid = 'ledger'::regclass \gset
VACUUM (FREEZE, ANALYZE) :layer_of_ledger;
VACUUM ANALYZE ledger;
SELECT relpages, relallvisible FROM pg_class WHERE oid = :'layer_of_ledger'::regclass;
\echo a cursor goes on reading the rows of its own time while the branch is written ahead of it
SET rowbranch.branch = 'b';
SET rowbranch_test.probes_before_hash = -3;
BEGIN;
DECLARE two_ranges CURSOR FOR
    SELECT part.id, part.amount
      FROM (VALUES (10001), (1)) AS range(first_id)
     CROSS JOIN LATERAL (SELECT id, amount FROM ledger WHERE id BETWEEN first_id AND first_id + 4999 ORDER BY id LIMIT 5000) AS part;
MOVE 5000 IN two_ranges;
SET rowbranch_test.probes_before_hash = -2;
UPDATE ledger SET amount = 7 WHERE id IN (4001, 4002, 4003);
SET rowbranch_test.probes_before_hash = -3;
MOVE 4000 IN two_ranges;
FETCH 4 IN two_ranges;
MOVE ALL IN two_ranges;
ROLLBACK;
RESET rowbranch_test.probes_before_hash;
\echo rows given by the statement meet a row of the branch, a row of main, a row deleted on the branch and a new one
BEGIN;
DELETE FROM ledger WHERE id = 402;
INSERT INTO ledger VALUES (400, 10), (401, 10), (402, 10), (20001, 10), (20001, 11) ON CONFLICT DO NOTHING RETURNING id, amount;
INSERT INTO ledger VALUES (800, 10), (801, 10), (20002, 10) ON CONFLICT (id) DO UPDATE SET amount = ledger.amount + excluded.amount RETURNING id, amount;
SELECT id, amount FROM ledger WHERE id IN (400, 401, 402, 800, 801) OR id > 20000 ORDER BY id;
ROLLBACK;
\echo rows copied to the branch while a statement runs are not counted beside the rows they are copies of
CREATE TABLE picks (id int);
BEGIN;
SET LOCAL rowbranch_test.probes_before_hash = 0;
WITH pick AS (INSERT INTO picks SELECT id FROM ledger WHERE id < 3 RETURNING id)
UPDATE ledger SET amount = (SELECT count(*) FROM ledger) FROM pick WHERE ledger.id = pick.id RETURNING ledger.*;
ROLLBACK;
RESET rowbranch.branch;

CREATE TABLE people (name name PRIMARY KEY, age int NOT NULL);
INSERT INTO people SELECT 'p' || g, 0 FROM generate_series(1, 1000) g;
VACUUM ANALYZE people;
SELECT rowbranch.enable('people');
SET rowbranch.branch = 'b';
BEGIN;
WITH pick AS (INSERT INTO picks SELECT 1 FROM people WHERE name = 'p1' RETURNING id)
UPDATE people SET age = (SELECT count(*) FROM people) FROM pick WHERE name = 'p1' RETURNING people.*;
ROLLBACK;
UPDATE people SET age = 1 WHERE substr(name::text, 2)::int % 2 = 0;
SELECT count(*), count(DISTINCT name), sum(age) FROM people;
RESET rowbranch.branch;
\echo a key of a composite type is read in its order, in both directions
CREATE TYPE place AS (shelf int, box text);
CREATE TABLE parts (id place PRIMARY KEY, n int NOT NULL, moved int NOT NULL);
INSERT INTO parts SELECT ROW(g, left(repeat(md5(g::text), 30), g * 37 % 230))::place, g, 0 FROM generate_series(1, 3000) g;
SELECT rowbranch.enable('parts');
SET rowbranch.branch = 'b';
UPDATE parts SET moved = 1 WHERE n % 5 > 0;
VACUUM ANALYZE parts;
CREATE FUNCTION moved_in_pages() RETURNS bigint LANGUAGE plpgsql SET enable_sort = off AS $$
DECLARE moved_in_all bigint := 0; moved_in_one bigint;
BEGIN
    FOR page IN 1 .. 40 LOOP
        EXECUTE format('SELECT sum(moved) FROM (SELECT * FROM parts WHERE n > 7 ORDER BY id %s LIMIT %s) AS part', CASE page % 2 WHEN 0 THEN 'DESC' END, page * 50) INTO moved_in_one;
        moved_in_all := moved_in_all + moved_in_one;
    END LOOP;
    RETURN moved_in_all;
END $$;
SELECT moved_in_pages();
RESET rowbranch.branch;

CREATE FUNCTION shared_sets(OUT most_bytes bigint, OUT sets_now int) LANGUAGE c AS 'rowbranch_test', 'shared_sets';
CREATE TABLE coins (id uuid PRIMARY KEY, amount int NOT NULL, weight int NOT NULL);
INSERT INTO coins SELECT md5(g::text)::uuid, 0, 0 FROM generate_series(1, 24000) g;
CREATE INDEX ON coins (amount);
SELECT rowbranch.enable('coins');
SELECT layer AS layer_of_coins FROM rowbranch.enabled WHERE relid = 'coins'::regclass \gset
SELECT rowbranch.create_branch('level_1');
SELECT count(rowbranch.create_branch('level_' || g, 'level_' || g - 1)) AS branches FROM generate_series(2, 6) g;
SELECT format('SET rowbranch.branch = %L', 'level_' || g), format('UPDATE coins SET amount = %s WHERE get_byte(uuid_send(id), 0) %% 3 = %s', g, g % 3) FROM generate_series(1, 6) g \gexec
ANALYZE :layer_of_coins;
\echo each set of keys held for a branch of six levels has the memory of a hash
SET rowbranch_test.probes_before_hash = 0;
SET work_mem = '64kB';
SET max_parallel_workers_per_gather = 0;
SELECT count(*), sum(amount) FROM coins;
SELECT sets, sets_in_part, bytes > 131072 AS is_more_than_a_hash, bytes <= 131072 * sets AS fits FROM rowbranch.hidden_keys_read();
\echo a set of keys held for three processes has the memory of three hashes, one held for a single process has that of one
RESET max_parallel_workers_per_gather;
SET parallel_setup_cost = 1e10;
BEGIN;
UPDATE coins SET amount = 1;
ANALYZE :layer_of_coins;
SELECT count(*), sum(amount) FROM coins;
SELECT sets_in_part > 0 AS holds_a_part, bytes <= 131072 * sets AS fits FROM rowbranch.hidden_keys_read();
SET parallel_setup_cost = 0;
SET parallel_tuple_cost = 0;
SET min_parallel_table_scan_size = 0;
SELECT sets_now FROM shared_sets();
SELECT count(*), sum(amount) FROM coins;
SELECT most_bytes > 131072 AS is_more_than_a_hash, most_bytes <= 131072 * 3 AS fits, sets_now FROM shared_sets();
ROLLBACK;
SET parallel_setup_cost = 0;
SET parallel_tuple_cost = 0;
SET min_parallel_table_scan_size = 0;
\echo keys held by several processes go with a statement that fails
RESET work_mem;
SELECT count(1 / amount) FROM coins;
SELECT most_bytes > 0 AS holds_keys, sets_now FROM shared_sets();
\echo a function that reads the table of the parallel statement calling it asks the keys that are held already
CREATE FUNCTION coins_of(amount_wanted int) RETURNS bigint LANGUAGE sql STABLE PARALLEL SAFE AS 'SELECT count(*) FROM coins WHERE amount = amount_wanted';
SELECT amount, count(*), max(CASE WHEN get_byte(uuid_send(id), 5) = 4 THEN coins_of(amount) END) FROM coins GROUP BY amount ORDER BY amount;
\echo keys gathered after the branch was written are those of the time of the cursor
CREATE FUNCTION rows_left_in(reading refcursor) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE moved bigint;
BEGIN
    MOVE ALL IN reading;
    GET DIAGNOSTICS moved = ROW_COUNT;
    RETURN moved;
END $$;
SET max_parallel_workers_per_gather = 0;
SET rowbranch_test.probes_before_hash = 50;
BEGIN;
DECLARE before_the_write CURSOR FOR SELECT id, amount FROM coins WHERE get_byte(uuid_send(id), 0) % 3 = 1;
MOVE 1 IN before_the_write;
UPDATE coins SET amount = 9;
SELECT rows_left_in('before_the_write');
SELECT count(*), sum(amount) FROM coins;
ROLLBACK;
SELECT count(*) - 1 AS rows_left FROM coins WHERE get_byte(uuid_send(id), 0) % 3 = 1;
\echo a row updated in place is found through the table and through the index
SET rowbranch_test.probes_before_hash = 0;
CREATE TEMP TABLE picked AS SELECT id FROM coins WHERE amount = 6 ORDER BY id LIMIT 10;
UPDATE coins SET weight = 1 WHERE id IN (SELECT id FROM picked);
UPDATE coins SET weight = 2 WHERE id IN (SELECT id FROM picked);
SELECT count(*), sum(weight) FROM coins;
VACUUM ANALYZE :layer_of_coins;
SELECT count(*), sum(weight) FROM coins;
RESET rowbranch_test.probes_before_hash;

\echo a page deep into the branch reads as many rows of the branch as the first page
CREATE FUNCTION rows_of_the_branch_read(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, SUMMARY OFF, FORMAT json) ' || statement INTO plan;
    RETURN (SELECT sum((step ->> 'Actual Rows')::numeric + coalesce((step ->> 'Rows Removed by Filter')::numeric, 0))
              FROM jsonb_path_query(plan, 'strict $.** ? (@."Relation Name" starts with "layer_")') AS step);
END $$;
CREATE TABLE seats (hall int, seat text, taken int NOT NULL, price numeric NOT NULL, PRIMARY KEY (hall, seat));
INSERT INTO seats SELECT g / 100, to_char(g % 100, 'FM00'), 0, g % 50 FROM generate_series(0, 9999) g;
CREATE INDEX ON seats (price);
RESET rowbranch.branch;
SELECT rowbranch.enable('seats');
SET rowbranch.branch = 'level_1';
UPDATE seats SET taken = 1;
UPDATE coins SET amount = 1;
ANALYZE seats, coins;
SELECT statement, rows_of_the_branch_read('SELECT * FROM ' || statement) <= 6 AS reads_the_page
  FROM (VALUES ('coins ORDER BY id LIMIT 5'), ('coins WHERE id > ''c0000000-0000-0000-0000-000000000000'' ORDER BY id LIMIT 5'),
               ('coins WHERE id < ''40000000-0000-0000-0000-000000000000'' ORDER BY id DESC LIMIT 5'),
               ('seats WHERE (hall, seat) > (70, ''50'') ORDER BY hall, seat LIMIT 5'),
               ('seats WHERE (hall, seat) < (30, ''50'') ORDER BY hall DESC, seat DESC LIMIT 5')) AS page(statement);
\echo a scan whose every row is hidden gathers the keys instead of looking for each
SET enable_seqscan = off;
SELECT count(*) FROM coins WHERE amount = 0;
SELECT sets, probes < 1000 AS looked_for_few FROM rowbranch.hidden_keys_read();
\echo a scan of few rows through an index does not gather the keys of the whole table
SELECT count(*), sum(taken) FROM seats WHERE price = 5;
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
\echo a scan along the key reads the hidden keys beside it and gathers none
SET rowbranch.branch = 'b';
SELECT count(*), sum(amount) FROM ledger WHERE id BETWEEN 1001 AND 4000;
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
\echo a scan of main after one of a source does not expect to look as often as that one did
SET max_parallel_workers_per_gather = 0;
SELECT rowbranch.create_branch('source');
SET rowbranch.branch = 'source';
UPDATE ledger SET amount = 1 WHERE id % 50 = 0;
SELECT rowbranch.create_branch('copy', 'source');
SET rowbranch.branch = 'copy';
UPDATE ledger SET amount = 2 WHERE id % 50 = 0;
VACUUM ANALYZE;
SELECT count(*), sum(amount) FROM ledger WHERE id BETWEEN 1001 AND 4000;
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
RESET enable_seqscan;
RESET rowbranch.branch;
RESET parallel_setup_cost;
RESET parallel_tuple_cost;
RESET min_parallel_table_scan_size;

\echo what main changed before the branch was made is not asked about, takes no memory from the keys and does not hold up a page
CREATE FUNCTION history_is_sorted(statement text) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN jsonb_path_exists(plan, '$.** ? (@."Node Type" == "Sort")."Plans"[*] ? (@."Relation Name" starts with "hist_")');
END $$;
UPDATE coins SET weight = 3;
UPDATE coins SET weight = 1;
SELECT rowbranch.create_branch('late');
SET rowbranch.branch = 'late';
UPDATE coins SET amount = 5 WHERE get_byte(uuid_send(id), 0) = 7;
VACUUM ANALYZE;
SET rowbranch_test.probes_before_hash = -2;
SELECT count(*), sum(amount), sum(weight) FROM coins;
SELECT probes FROM rowbranch.hidden_keys_read();
SET rowbranch_test.probes_before_hash = 0;
SET work_mem = '64kB';
SELECT count(*), sum(amount), sum(weight) FROM coins;
SELECT sets, sets_in_part FROM rowbranch.hidden_keys_read();
RESET work_mem;
SELECT history_is_sorted('SELECT * FROM coins ORDER BY id LIMIT 5');
\echo what main changed after it is, before statistics tell of it
RESET rowbranch.branch;
UPDATE coins SET weight = 2;
SET rowbranch.branch = 'late';
SELECT history_is_sorted('SELECT * FROM coins ORDER BY id LIMIT 5');
SELECT count(*), sum(amount), sum(weight) FROM coins;
SELECT sets, sets_in_part FROM rowbranch.hidden_keys_read();
RESET rowbranch_test.probes_before_hash;
RESET rowbranch.branch;
\echo a plan is chosen with what it costs to ask about the keys, for all rows and shared among processes, and to come back to a page
CREATE FUNCTION plan_of(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN (SELECT string_agg(concat_ws(' on ', node ->> 'Node Type', rtrim(node ->> 'Relation Name', '_0123456789')), ', ' ORDER BY place)
              FROM jsonb_path_query(plan, 'strict $.** ? (exists (@."Node Type"))') WITH ORDINALITY AS nodes (node, place));
END $$;
CREATE TABLE stones (id uuid PRIMARY KEY, kind int NOT NULL, note text NOT NULL);
INSERT INTO stones SELECT md5(g::text)::uuid, g * 7919 % 2000, repeat('x', 60) FROM generate_series(1, 40000) g;
CREATE INDEX ON stones (kind);
CREATE TABLE gems (LIKE stones INCLUDING ALL);
INSERT INTO gems SELECT * FROM stones;
SELECT rowbranch.enable('stones');
SELECT rowbranch.enable('gems');
SET rowbranch.branch = 'b';
UPDATE stones SET note = 'y' WHERE kind < 20;
UPDATE gems SET note = 'y';
VACUUM (FREEZE, ANALYZE);
SET max_parallel_workers_per_gather = 0;
SELECT plan_of('SELECT count(*) FROM gems');
SELECT plan_of('SELECT count(DISTINCT kind) FROM stones');
SET max_parallel_workers_per_gather = 2;
SET parallel_setup_cost = 0;
SET parallel_tuple_cost = 0;
SET min_parallel_table_scan_size = 0;
SET min_parallel_index_scan_size = 0;
SELECT plan_of('SELECT count(*) FROM gems');
RESET min_parallel_index_scan_size;
RESET min_parallel_table_scan_size;
RESET parallel_tuple_cost;
RESET parallel_setup_cost;
RESET max_parallel_workers_per_gather;
\echo a join is not believed about its rows before it has looked for some of the keys
CREATE FUNCTION numbers(rows_given int) RETURNS SETOF int LANGUAGE plpgsql ROWS 1000000 AS 'BEGIN RETURN QUERY SELECT generate_series(1, rows_given); END';
SET enable_hashjoin = off;
SET enable_mergejoin = off;
SELECT count(gems.id) FROM numbers(200) AS number LEFT JOIN gems ON gems.id = md5(number::text)::uuid;
SELECT sets FROM rowbranch.hidden_keys_read();
SELECT count(gems.id) FROM numbers(5000) AS number LEFT JOIN gems ON gems.id = md5(number::text)::uuid;
SELECT sets FROM rowbranch.hidden_keys_read();
RESET enable_mergejoin;
RESET enable_hashjoin;
RESET rowbranch.branch;
\echo a scan that goes on past the rows it was planned for gathers the keys
SELECT rowbranch.create_branch('cut');
SET rowbranch.branch = 'cut';
UPDATE gems SET note = 'z' WHERE kind < 410;
CREATE TABLE names (id text COLLATE "und-x-icu" PRIMARY KEY, kind int NOT NULL, note text NOT NULL);
INSERT INTO names SELECT id, kind, note FROM stones;
CREATE INDEX ON names (kind);
SELECT rowbranch.enable('names');
UPDATE names SET note = 'z' WHERE kind < 410;
SET default_statistics_target = 400;
VACUUM (FREEZE, ANALYZE);
SELECT count(*) FROM gems WHERE kind BETWEEN (SELECT 0) AND (SELECT 2000);
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
\echo keys that a collation compares are gathered for fewer rows
SELECT count(*) FROM gems WHERE kind < 22;
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
SELECT count(*) FROM names WHERE kind < 22;
SELECT sets, keys_whole FROM rowbranch.hidden_keys_read();
\echo and so are keys that several processes look for
SET max_parallel_workers_per_gather = 2;
SET max_parallel_workers = 0;
SET parallel_setup_cost = 0;
SET parallel_tuple_cost = 0;
SET min_parallel_table_scan_size = 0;
SET min_parallel_index_scan_size = 0;
SELECT count(*) FROM gems WHERE kind < 75;
SELECT sets, probes < 100 AS at_once FROM rowbranch.hidden_keys_read();
RESET min_parallel_index_scan_size;
RESET min_parallel_table_scan_size;
RESET parallel_tuple_cost;
RESET parallel_setup_cost;
RESET max_parallel_workers;
RESET max_parallel_workers_per_gather;
RESET default_statistics_target;
RESET rowbranch.branch;
\echo the rows main still gives are told where the branch changed every row, and where its parent went on changing others
CREATE TABLE grains (id int PRIMARY KEY, weight int NOT NULL);
INSERT INTO grains SELECT g, 0 FROM generate_series(1, 25000) g;
SELECT rowbranch.enable('grains');
CREATE FUNCTION rows_told_of_main() RETURNS int LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXPLAIN (FORMAT json) SELECT * FROM grains INTO plan;
    RETURN jsonb_path_query_first(plan, 'strict $.** ? (@."Relation Name" == "grains")') ->> 'Plan Rows';
END $$;
SET rowbranch.branch = 'b';
UPDATE grains SET weight = 1;
VACUUM ANALYZE;
SELECT rows_told_of_main() < 100 AS none_is_left;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('dune');
SET rowbranch.branch = 'dune';
UPDATE grains SET weight = 2 WHERE id % 10 = 0;
SELECT rowbranch.create_branch('slope', 'dune');
UPDATE grains SET weight = 2 WHERE id % 2 = 1;
SET rowbranch.branch = 'slope';
SELECT rows_told_of_main() BETWEEN 22500 / 2 AND 22500 * 2 AS nine_tenths_are_left;
RESET rowbranch.branch;

CREATE ROLE regress_rb_reader;
GRANT SELECT ON ledger TO regress_rb_reader;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_reader;
ALTER TABLE ledger ENABLE ROW LEVEL SECURITY;
CREATE POLICY first_hundred ON ledger USING (id <= 100);
\echo a role is not told how many keys its policy hides, by a function or by a message
SET ROLE regress_rb_reader;
SET rowbranch.branch = 'b';
SET rowbranch_test.probes_before_hash = 0;
SELECT count(*) FROM ledger;
SET client_min_messages = debug1;
SELECT count(*) FROM ledger;
RESET client_min_messages;
SELECT keys_whole > 0 AS was_told FROM rowbranch.hidden_keys_read();
RESET ROLE;
SELECT count(*) FROM ledger;
SELECT keys_whole > 0 AS was_told FROM rowbranch.hidden_keys_read();
RESET rowbranch_test.probes_before_hash;
RESET rowbranch.branch;

\echo a role to which no policy shows a row changes none
CREATE TABLE sealed (id int PRIMARY KEY, amount int NOT NULL);
INSERT INTO sealed SELECT g, 0 FROM generate_series(1, 10) g;
ALTER TABLE sealed ENABLE ROW LEVEL SECURITY;
GRANT ALL ON sealed TO regress_rb_reader;
SELECT rowbranch.enable('sealed');
SET rowbranch.branch = 'b';
SET ROLE regress_rb_reader;
MERGE INTO sealed s USING (VALUES (1), (2)) AS given (id) ON s.id = given.id WHEN MATCHED THEN UPDATE SET amount = 1 RETURNING s.id;
RESET ROLE;
SELECT count(*), sum(amount) FROM sealed;
RESET rowbranch.branch;

\echo keys are not read in their order where the operator class has no operator for it
CREATE TYPE mark AS (place int);
CREATE FUNCTION is_mark(a mark, b mark) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'record_eq';
CREATE FUNCTION is_mark_before(a mark, b mark) RETURNS boolean LANGUAGE internal IMMUTABLE STRICT AS 'record_lt';
CREATE FUNCTION order_of_marks(a mark, b mark) RETURNS int LANGUAGE internal IMMUTABLE STRICT AS 'btrecordcmp';
CREATE OPERATOR = (LEFTARG = mark, RIGHTARG = mark, FUNCTION = is_mark, COMMUTATOR = =);
CREATE OPERATOR < (LEFTARG = mark, RIGHTARG = mark, FUNCTION = is_mark_before);
CREATE OPERATOR CLASS marks DEFAULT FOR TYPE mark USING btree AS OPERATOR 1 <, OPERATOR 3 =, FUNCTION 1 order_of_marks(mark, mark);
CREATE TABLE marked (id mark PRIMARY KEY, amount int NOT NULL);
INSERT INTO marked SELECT ROW(g)::mark, 0 FROM generate_series(1, 100) g;
SELECT rowbranch.enable('marked');
SET rowbranch.branch = 'b';
UPDATE marked SET amount = 1 WHERE (id).place % 10 = 0;
SET rowbranch_test.probes_before_hash = -3;
SELECT count(*), sum(amount) FROM marked;
RESET rowbranch_test.probes_before_hash;
RESET rowbranch.branch;

\echo functions in PL/pgSQL that compare keys find names in pg_catalog for a role that may not read the whole table, and by its search_path for one that may
CREATE TYPE stamp AS (place int);
CREATE FUNCTION is_stamp(a stamp, b stamp) RETURNS boolean LANGUAGE plpgsql IMMUTABLE STRICT AS $$ BEGIN RETURN a.place = b.place; END $$;
CREATE FUNCTION is_stamp_before(a stamp, b stamp) RETURNS boolean LANGUAGE plpgsql IMMUTABLE STRICT AS $$ BEGIN RETURN a.place < b.place; END $$;
CREATE FUNCTION order_of_stamps(a stamp, b stamp) RETURNS int LANGUAGE plpgsql IMMUTABLE STRICT AS $$ BEGIN RETURN CASE WHEN a.place = b.place THEN 0 WHEN a.place < b.place THEN -1 ELSE 1 END; END $$;
CREATE OPERATOR = (LEFTARG = stamp, RIGHTARG = stamp, FUNCTION = is_stamp, COMMUTATOR = =);
CREATE OPERATOR < (LEFTARG = stamp, RIGHTARG = stamp, FUNCTION = is_stamp_before);
CREATE OPERATOR CLASS stamps DEFAULT FOR TYPE stamp USING btree AS OPERATOR 1 <, OPERATOR 3 =, FUNCTION 1 order_of_stamps(stamp, stamp);
CREATE TABLE stamped (id stamp PRIMARY KEY, amount int NOT NULL);
INSERT INTO stamped SELECT ROW(g)::stamp, 0 FROM generate_series(1, 100) g;
ANALYZE stamped;
SELECT rowbranch.enable('stamped');
SET rowbranch.branch = 'b';
UPDATE stamped SET amount = 1 WHERE (id).place % 2 = 0;
CREATE SCHEMA found_first;
CREATE FUNCTION found_first.is_same(integer, integer) RETURNS boolean LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN RAISE 'found by the search_path of the session'; END $$;
CREATE OPERATOR found_first.= (LEFTARG = integer, RIGHTARG = integer, FUNCTION = found_first.is_same);
GRANT USAGE ON SCHEMA found_first TO regress_rb_reader;
GRANT SELECT (amount) ON stamped TO regress_rb_reader;
SET ROLE regress_rb_reader;
SET search_path = found_first, pg_catalog, public;
EXPLAIN (COSTS OFF) SELECT id FROM stamped;
SELECT count(*), sum(amount) FROM stamped;
SHOW search_path;
RESET ROLE;
GRANT SELECT ON stamped TO regress_rb_reader;
SET ROLE regress_rb_reader;
SELECT count(*), sum(amount) FROM stamped;
RESET search_path;
RESET ROLE;
RESET rowbranch.branch;

\echo a condition of the reader is looked for by an index, and not ahead of a policy that hides rows
CREATE TABLE priced (price numeric PRIMARY KEY);
INSERT INTO priced SELECT generate_series(1, 100);
SELECT rowbranch.enable('priced');
GRANT SELECT ON priced TO regress_rb_reader;
CREATE FUNCTION looked_for(statement text) RETURNS jsonb LANGUAGE plpgsql SET enable_seqscan = off AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN jsonb_path_query_array(plan, 'strict $.** ? (@."Index Name" == "priced_pkey")."Index Cond"');
END $$;
SET rowbranch.branch = 'b';
SELECT looked_for('SELECT price FROM priced WHERE price < 5');
ALTER TABLE priced ENABLE ROW LEVEL SECURITY;
CREATE POLICY cheap ON priced USING (price * 1 < 50);
SET ROLE regress_rb_reader;
SELECT looked_for('SELECT price FROM priced WHERE price < 5');
RESET ROLE;
ALTER POLICY cheap ON priced USING (true);
SET ROLE regress_rb_reader;
SELECT looked_for('SELECT price FROM priced WHERE price < 5');
RESET ROLE;
RESET rowbranch.branch;
\echo a write asks a policy about no row that the branch has written over
CREATE TABLE shares (id int PRIMARY KEY, parts int NOT NULL);
INSERT INTO shares VALUES (1, 0), (2, 1);
SELECT rowbranch.enable('shares');
GRANT SELECT, UPDATE ON shares TO regress_rb_reader;
CREATE POLICY divided ON shares USING (100 / parts > 1) WITH CHECK (true);
ALTER TABLE shares ENABLE ROW LEVEL SECURITY;
SET rowbranch.branch = 'b';
UPDATE shares SET parts = 2 WHERE id = 1;
SET ROLE regress_rb_reader;
UPDATE shares SET parts = parts + 1;
UPDATE shares SET parts = parts + 1 WHERE random() >= 0;
RESET ROLE;
\echo and a branch reads no earlier row of the branch above its parent where the parent has written one
SELECT rowbranch.create_branch('b_child', 'b');
SET rowbranch.branch = 'b_child';
UPDATE shares SET parts = 7 WHERE id = 1;
SELECT rowbranch.create_branch('b_grandchild', 'b_child');
SET rowbranch.branch = 'b';
UPDATE shares SET parts = 8 WHERE id = 1;
SET rowbranch.branch = 'b_grandchild';
SELECT * FROM shares ORDER BY id;
RESET rowbranch.branch;

\echo a table is read in the order of its key where the hidden keys do not fit in the memory of the plan
CREATE FUNCTION way_of_reading(relation text, statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (COSTS OFF, FORMAT json) ' || statement INTO plan;
    RETURN (SELECT string_agg(concat(CASE WHEN (step ->> 'Parallel Aware')::boolean THEN 'Parallel ' END, step ->> 'Node Type', ' ' || (step ->> 'Index Name')), ', ')
              FROM jsonb_path_query(plan, 'strict $.** ? (@."Relation Name" == $relation)', jsonb_build_object('relation', relation)) AS step);
END $$;
CREATE TABLE crates (id uuid PRIMARY KEY, weight int NOT NULL, label text NOT NULL);
INSERT INTO crates SELECT md5(g::text)::uuid, 0, repeat('x', 100) FROM generate_series(1, 60000) g;
SELECT rowbranch.enable('crates');
SET rowbranch.branch = 'b';
UPDATE crates SET weight = 1;
VACUUM ANALYZE;
SET work_mem = '64kB';
SELECT memory, processes, way_of_reading('crates', 'SELECT sum(weight) FROM crates') AS way
  FROM (VALUES (1, 1), (1, 3), (2, 1), (2, 3), (8, 1)) AS setting(memory, processes),
       LATERAL (SELECT set_config('hash_mem_multiplier', memory::text, false), set_config('max_parallel_workers_per_gather', (processes - 1)::text, false)) AS set_now
 WHERE set_now IS NOT NULL;
RESET ALL;
SET rowbranch.branch = 'b';
\echo a write on a branch expects as many rows as the keys it names
CREATE TABLE picked_crates AS SELECT id FROM crates ORDER BY id LIMIT 100;
ANALYZE picked_crates;
CREATE FUNCTION most_rows_expected_of_a_join(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN (SELECT max((step ->> 'Plan Rows')::numeric) FROM jsonb_path_query(plan, 'strict $.** ? (exists (@."Join Type"))') AS step);
END $$;
SELECT most_rows_expected_of_a_join('UPDATE crates SET weight = 2 FROM picked_crates AS picked WHERE picked.id = crates.id') AS rows_expected;
RESET rowbranch.branch;
\echo a branch is told of its own rows of the layer, counted once for a plan and not at all for one key
SELECT count(rowbranch.create_branch(name)) AS branches FROM unnest('{few_crates,no_crates}'::text[]) AS name;
SET rowbranch.branch = 'few_crates';
UPDATE crates SET weight = 1 WHERE get_byte(uuid_send(id), 0) < 20;
VACUUM ANALYZE;
CREATE FUNCTION told_to_plan(statement text, OUT rows_of_the_layer numeric, OUT pages_read numeric) LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    FOR attempt IN 1 .. 2 LOOP
        EXECUTE 'EXPLAIN (BUFFERS, FORMAT json) ' || statement INTO plan;
    END LOOP;
    rows_of_the_layer := (SELECT max((step ->> 'Plan Rows')::numeric) FROM jsonb_path_query(plan, 'strict $.** ? (@."Relation Name" starts with "layer_")') AS step);
    pages_read := (plan -> 0 -> 'Planning' ->> 'Shared Hit Blocks')::numeric + (plan -> 0 -> 'Planning' ->> 'Shared Read Blocks')::numeric;
END $$;
SELECT rows_of_the_layer BETWEEN 4000 AND 5500 AS are_those_of_the_branch, pages_read < 30 AS is_counted_once FROM told_to_plan('SELECT * FROM crates');
SELECT pages_read < 5 AS is_not_counted FROM told_to_plan('SELECT * FROM crates WHERE id = md5(''7'')::uuid');
SET rowbranch.branch = 'no_crates';
SELECT rows_of_the_layer > 100 AS are_those_of_ten_pages FROM told_to_plan('SELECT * FROM crates');
SET rowbranch.branch = 'b';
SELECT rows_of_the_layer BETWEEN 55000 AND 66000 AS are_those_of_the_branch, pages_read < 150 AS is_counted_once FROM told_to_plan('SELECT * FROM crates');
RESET rowbranch.branch;
ALTER TABLE crates ALTER COLUMN weight SET (n_distinct = -0.2);
ANALYZE crates;
CREATE FUNCTION groups_expected(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE plan jsonb;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN plan -> 0 -> 'Plan' -> 'Plan Rows';
END $$;
SET rowbranch.branch = 'few_crates';
SELECT groups_expected('SELECT weight FROM crates GROUP BY weight') BETWEEN 11000 AND 15000 AS are_those_of_the_branch;
RESET rowbranch.branch;

\echo and by distance a branch of few rows reads few of the rows of the others
CREATE TABLE stops (id int PRIMARY KEY, place point NOT NULL);
INSERT INTO stops SELECT g, point(g, 0) FROM generate_series(1, 5000) g;
CREATE INDEX stops_place ON stops USING gist (place);
SELECT rowbranch.enable('stops');
SET rowbranch.branch = 'b';
UPDATE stops SET place = place;
SET rowbranch.branch = 'few_crates';
UPDATE stops SET place = point(9000, 0) WHERE id = 7;
VACUUM ANALYZE;
SELECT rows_of_the_branch_read('SELECT id FROM stops ORDER BY place <-> point(1, 0) LIMIT 3') < 100 AS reads_few_rows_of_the_others;
SELECT id FROM stops ORDER BY place <-> point(9001, 0) LIMIT 2;
RESET rowbranch.branch;

\echo a role reads a branch also where new functions are not open to every role
SET client_min_messages = warning;
DROP EXTENSION pg_rowbranch CASCADE;
RESET client_min_messages;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('ledger');
SELECT rowbranch.create_branch('b');
SET rowbranch.branch = 'b';
SET ROLE regress_rb_reader;
SELECT count(*) FROM ledger;
RESET ROLE;
RESET rowbranch.branch;
\c :home :boot
DROP DATABASE regress_rb_hidden_keys;
DROP ROLE regress_rb_reader;
