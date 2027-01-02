\set VERBOSITY terse
\pset format unaligned
\pset tuples_only on
\setenv PGDATABASE :DBNAME
CREATE SCHEMA shop;
SET search_path = shop;
CREATE TABLE customer (id integer PRIMARY KEY, city text, email text, visits integer DEFAULT 0, seen integer DEFAULT 0);
INSERT INTO customer SELECT n, 'town', 'old' FROM generate_series(1, 6) AS n;
SELECT rowbranch.enable('customer'), rowbranch.set_merge_rule('customer', 'visits', 'sum'), rowbranch.set_merge_rule('customer', 'seen', 'mine'), rowbranch.create_branch('b');
CREATE FUNCTION rows_here() RETURNS text LANGUAGE sql AS $$
    SELECT coalesce(string_agg(concat_ws(' ', id, city, email, nullif(visits, 0) || ' visits', 'seen ' || nullif(seen, 0)), ', ' ORDER BY id), 'none') FROM customer WHERE id IN (1, 2, 10)
$$;
CREATE FUNCTION said(giver text, word text, VARIADIC ids integer[]) RETURNS text LANGUAGE sql AS $$
    SELECT concat(word, count(rowbranch.resolve(giver, 'customer', jsonb_build_object('id', id), word))) FROM unnest(ids) AS id
$$;
CREATE FUNCTION decided(giver text) RETURNS text LANGUAGE sql AS $$
    SELECT concat('asks ', (SELECT string_agg(concat_ws(' ', tbl, pk ->> 'id', columns), ', ' ORDER BY tbl::text, pk) FROM rowbranch.conflicts_from(giver)),
                  '; decided ', (SELECT string_agg(concat_ws(' ', tbl, pk ->> 'id', decision, columns), ', ' ORDER BY tbl::text, pk) FROM rowbranch.decided_from(giver)))
$$;
CREATE FUNCTION steps(giver text, taker text, VARIADIC steps text[]) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
    step text;
    answer text;
    way_on text;
BEGIN
    BEGIN
        FOREACH step IN ARRAY steps LOOP
            PERFORM set_config('rowbranch.branch', CASE WHEN step LIKE 'there: %' THEN giver ELSE taker END, true);
            step := replace(replace(regexp_replace(step, '^(there|here): ', ''), 'THERE', quote_literal(giver)), 'TAKER', quote_literal(taker));
            BEGIN
                IF step LIKE 'SELECT %' THEN
                    FOR answer IN EXECUTE step LOOP
                        RETURN NEXT answer;
                    END LOOP;
                ELSE
                    EXECUTE step;
                END IF;
            EXCEPTION WHEN OTHERS THEN
                GET STACKED DIAGNOSTICS way_on = PG_EXCEPTION_HINT;
                RETURN NEXT concat_ws(' / ', SQLSTATE || ' ' || SQLERRM, nullif(way_on, ''));
            END;
        END LOOP;
        RAISE EXCEPTION USING ERRCODE = 'RB000';
    EXCEPTION WHEN SQLSTATE 'RB000' THEN
        NULL;
    END;
END
$$;
CREATE FUNCTION in_both_ways(VARIADIC calls text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT told FROM (VALUES ('b', 'main'), ('main', 'b')) AS sides(giver, taker)
     CROSS JOIN LATERAL (SELECT format('-- from %s', giver) UNION ALL SELECT steps(giver, taker, VARIADIC calls)) AS listed(told)
$$;

\echo == a row is refused whole, before the other side changes it and after
CREATE FUNCTION before_and_after(there text, here text, refuses text DEFAULT $$SELECT said(THERE, 'refused', 1)$$, VARIADIC reads text[] DEFAULT ARRAY['SELECT decided(THERE)']) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT concat(call, ' of ', giver, CASE WHEN orders.before = orders.after THEN ': ' || orders.before ELSE concat(' before: ', orders.before, ' / after: ', orders.after) END)
      FROM (VALUES ('merge', 'b', 'main'), ('merge_from', 'main', 'b')) AS calls(call, giver, taker)
     CROSS JOIN LATERAL (SELECT reads || ARRAY[format('SELECT ''takes '' || rowbranch.%s(THERE)', call), 'SELECT rows_here()']) AS at_last(steps)
     CROSS JOIN LATERAL (SELECT (SELECT string_agg(told, ' | ') FROM steps(giver, taker, VARIADIC ARRAY['there: ' || there, refuses, 'here: ' || here] || at_last.steps) AS told),
                                (SELECT string_agg(told, ' | ') FROM steps(giver, taker, VARIADIC ARRAY['there: ' || there, 'here: ' || here, refuses] || at_last.steps) AS told)) AS orders(before, after)
$$;
\echo one column clashes and the other does not
SELECT before_and_after($$UPDATE customer SET city = 'there', email = 'BAD' WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$);
\echo no column clashes
SELECT before_and_after($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$);
\echo one side deletes it
SELECT before_and_after($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, $$DELETE FROM customer WHERE id = 1$$);
SELECT before_and_after($$DELETE FROM customer WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$);
\echo both insert it
SELECT before_and_after($$INSERT INTO customer VALUES (10, 'there', 'BAD')$$, $$INSERT INTO customer VALUES (10, 'here', 'old')$$, $$SELECT said(THERE, 'refused', 10)$$);
\echo a column that adds up, alone and beside a clash
SELECT before_and_after($$UPDATE customer SET visits = visits + 5 WHERE id = 1$$, $$UPDATE customer SET visits = visits + 3 WHERE id = 1$$);
SELECT before_and_after($$UPDATE customer SET city = 'there', visits = visits + 5 WHERE id = 1$$, $$UPDATE customer SET city = 'here', visits = visits + 5 WHERE id = 1$$);
\echo a column that the side which takes keeps
SELECT before_and_after($$UPDATE customer SET email = 'BAD', seen = 5 WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$);
SELECT before_and_after($$UPDATE customer SET city = 'there', seen = 5 WHERE id = 1$$, $$UPDATE customer SET city = 'here', seen = 3 WHERE id = 1$$);
\echo with 'mine' the column that does not clash is taken
SELECT in_both_ways($$there: UPDATE customer SET city = 'there', email = 'taken', visits = 5 WHERE id = 1$$, $$here: UPDATE customer SET city = 'here', visits = 3 WHERE id = 1$$, $$SELECT said(THERE, 'mine', 1)$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');

\echo == a refused row that changes again is listed again
CREATE FUNCTION after_another_change(here text, again text) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT concat(giver, CASE WHEN is_merged THEN ', merged before: ' ELSE ': ' END, (SELECT string_agg(told, ' | ') FROM steps(giver, taker, VARIADIC ARRAY[$a$there: UPDATE customer SET city = 'there', email = 'BAD', visits = 5 WHERE id = 1$a$,
               here, $a$SELECT said(THERE, 'refused', 1)$a$] || CASE WHEN is_merged THEN ARRAY['SELECT rowbranch.merge_from(THERE)'] ELSE '{}' END || ARRAY['there: ' || again, 'SELECT decided(THERE)', format('SELECT said(THERE, %L, 1)', word), 'SELECT decided(THERE)',
               'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()']) AS told))
      FROM (VALUES ('b', 'main'), ('main', 'b')) AS sides(giver, taker), (VALUES (false), (true)) AS earlier(is_merged), unnest('{mine,theirs,refused,undecided}'::text[]) WITH ORDINALITY AS words(word, nth)
     ORDER BY giver, is_merged, nth
$$;
\echo in no conflict
SELECT after_another_change('here: SELECT rows_here()', $$UPDATE customer SET email = 'BAD again', visits = 6 WHERE id = 1$$);
\echo in conflict
SELECT after_another_change($$here: UPDATE customer SET city = 'here', visits = 2 WHERE id = 1$$, $$UPDATE customer SET email = 'BAD again', city = 'there again' WHERE id = 1$$);

\echo == from one word to another
SELECT in_both_ways($$there: UPDATE customer SET city = 'there', email = 'taken' WHERE id = 1$$, $$here: UPDATE customer SET city = 'here' WHERE id = 1$$, $$SELECT said(THERE, 'mine', 1)$$, $$SELECT said(THERE, 'refused', 1)$$, 'SELECT decided(THERE)',
                    $$SELECT said(THERE, 'mine', 1)$$, 'SELECT decided(THERE)', $$SELECT said(THERE, 'undecided', 1)$$, $$SELECT said(THERE, 'mine', 1)$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');
SELECT in_both_ways($$there: UPDATE customer SET city = 'there', email = 'taken' WHERE id = 1$$, $$here: UPDATE customer SET city = 'here' WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, $$SELECT said(THERE, 'theirs', 1)$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');
\echo for a row in no conflict
SELECT in_both_ways($$there: UPDATE customer SET email = 'BAD' WHERE id IN (1, 2)$$, $$here: UPDATE customer SET city = 'here' WHERE id = 2$$, $$SELECT said(THERE, 'mine', 1)$$, $$SELECT said(THERE, 'mine', 2)$$, $$SELECT said(THERE, 'refused', 1, 2)$$, $$SELECT said(THERE, 'mine', 1, 2)$$, 'SELECT decided(THERE)',
                    'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');
\echo for a row that the other side did not change, or as this side did, and for none
SELECT in_both_ways($$there: UPDATE customer SET email = 'new' WHERE id = 1$$, $$here: UPDATE customer SET email = 'new' WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, $$SELECT said(THERE, 'refused', 2)$$, $$SELECT said(THERE, 'refused', 77)$$, $$SELECT said(THERE, 'reject', 1)$$);

\echo == a refusal goes on through the merges that follow
SELECT in_both_ways($$there: UPDATE customer SET city = 'there', email = 'BAD', visits = 5 WHERE id = 1$$, $$here: UPDATE customer SET city = 'here', visits = 3 WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, 'SELECT rowbranch.merge_from(THERE)', 'SELECT rowbranch.merge_from(THERE)',
                    $$there: UPDATE customer SET email = 'new' WHERE id = 2$$, 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()', 'SELECT decided(THERE)');
\echo what a branch refused of main is undone there by its merge
SELECT steps('main', 'b', $$there: UPDATE customer SET city = 'there', email = 'BAD', visits = 5 WHERE id = 1$$, $$here: UPDATE customer SET city = 'here', visits = 3 WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, 'SELECT rowbranch.merge_from(THERE)', $$there: UPDATE customer SET visits = visits + 10 WHERE id = 1$$,
             $$there: SELECT decided('b')$$, $$there: SELECT rowbranch.merge('b')$$, 'there: SELECT rows_here()');

\echo == the change that was refused is made again
CREATE FUNCTION made_again(VARIADIC steps_between text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT concat(change.kind, ' by ', giver, ': ', (SELECT string_agg(told, ' | ') FROM steps(giver, taker, VARIADIC array_replace(array_replace(
               ARRAY['there: ' || change.made, format('SELECT said(THERE, ''refused'', %s)', change.id)] || steps_between, 'MADE', 'there: ' || change.made), 'SET BACK', 'there: ' || change.set_back)
               || ARRAY['SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()']) AS told))
      FROM (VALUES ('b', 'main'), ('main', 'b')) AS sides(giver, taker),
           (VALUES (1, 'changed', 1, $a$UPDATE customer SET email = 'BAD' WHERE id = 1$a$, $a$UPDATE customer SET email = 'old' WHERE id = 1$a$),
                   (2, 'added up', 1, 'UPDATE customer SET visits = visits + 5 WHERE id = 1', 'UPDATE customer SET visits = visits - 5 WHERE id = 1'),
                   (3, 'deleted', 1, 'DELETE FROM customer WHERE id = 1', $a$INSERT INTO customer VALUES (1, 'town', 'old')$a$),
                   (4, 'inserted', 10, $a$INSERT INTO customer VALUES (10, 'there', 'BAD')$a$, 'DELETE FROM customer WHERE id = 10')) AS change(nth, kind, id, made, set_back)
     ORDER BY giver, change.nth
$$;
\echo after both sides took the row that the refusal kept
SELECT made_again('SELECT rowbranch.merge_from(THERE)', 'there: SELECT rowbranch.merge_from(TAKER)', 'MADE');
\echo after the row that was kept went on, and came over as well
SELECT made_again('SELECT rowbranch.merge_from(THERE)', 'there: SELECT rowbranch.merge_from(TAKER)', $$here: UPDATE customer SET city = 'here' WHERE id = 1$$, 'there: SELECT rowbranch.merge_from(TAKER)', 'MADE');
\echo after it was set back there and merged
SELECT made_again('SET BACK', 'SELECT rowbranch.merge_from(THERE)', 'MADE');
\echo after it was set back there, with no merge between
SELECT made_again('SET BACK', 'MADE');
\echo a refusal stands while the other side keeps the row
SELECT made_again($$here: UPDATE customer SET city = 'here' WHERE id = 2$$, 'there: SELECT rowbranch.merge_from(TAKER)');
\echo and is written once where the row is gone
SELECT in_both_ways($$there: UPDATE customer SET email = 'BAD' WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, 'SELECT rowbranch.merge_from(THERE)', 'there: SELECT rowbranch.merge_from(TAKER)',
                    'CREATE TEMP TABLE placed ON COMMIT DROP AS SELECT ctid AS place FROM rowbranch.decisions', 'there: SELECT rowbranch.merge_from(TAKER)', 'SELECT count(*) FROM rowbranch.decisions d JOIN placed ON d.ctid = place');
\echo and left as it is where the type of the key does not take the key any more
CREATE TYPE size AS ENUM ('small', 'large');
CREATE TABLE shirt (size size PRIMARY KEY, price integer);
SELECT rowbranch.enable('shirt');
SELECT in_both_ways($$there: INSERT INTO shirt VALUES ('small', 1), ('large', 5)$$, $$SELECT 'refuses ' || rowbranch.resolve(THERE, 'refused')$$, 'SELECT rowbranch.merge_from(THERE)', $$ALTER TYPE size RENAME VALUE 'large' TO 'big'$$,
                    'there: SELECT rowbranch.merge_from(TAKER)', 'there: SELECT count(*) FROM shirt', 'SELECT concat_ws('' '', pk, CASE WHEN seen IS NULL THEN ''matches no row'' ELSE ''as it was'' END) FROM rowbranch.decisions ORDER BY pk');
DROP TABLE shirt;
DROP TYPE size;
\echo a role that does not see the row merges
CREATE ROLE regress_rb_teller;
GRANT USAGE ON SCHEMA shop, rowbranch TO regress_rb_teller;
GRANT SELECT, INSERT, UPDATE, DELETE ON customer TO regress_rb_teller;
GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text) TO regress_rb_teller;
CREATE POLICY but_the_first ON customer TO regress_rb_teller USING (id <> 1);
ALTER TABLE customer ENABLE ROW LEVEL SECURITY;
SELECT made_again($$here: UPDATE customer SET city = 'here' WHERE id = 2$$, 'there: SET LOCAL ROLE regress_rb_teller', 'there: SELECT rowbranch.merge_from(TAKER)', 'RESET ROLE');
ALTER TABLE customer DISABLE ROW LEVEL SECURITY;
DROP POLICY but_the_first ON customer;
DROP OWNED BY regress_rb_teller;
DROP ROLE regress_rb_teller;

\echo == every listed row in one call
CREATE FUNCTION after_three_changes(VARIADIC calls text[]) RETURNS SETOF text LANGUAGE sql AS $$
    SELECT in_both_ways(VARIADIC ARRAY[$a$there: UPDATE customer SET city = 'there', email = 'BAD' WHERE id IN (1, 2, 3)$a$, $a$there: INSERT INTO customer VALUES (10, 'there', 'taken')$a$, $a$here: UPDATE customer SET city = 'here' WHERE id IN (1, 2)$a$] || calls)
$$;
SELECT after_three_changes($$SELECT 'decides ' || rowbranch.resolve(THERE, 'refused')$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');
SELECT after_three_changes($$SELECT said(THERE, 'refused', 2, 3)$$, $$there: UPDATE customer SET seen = 1 WHERE id IN (2, 3)$$, 'SELECT decided(THERE)', $$SELECT 'decides ' || rowbranch.resolve(THERE, 'mine')$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()');
SELECT after_three_changes($$SELECT said(THERE, 'refused', 2, 3)$$, $$there: UPDATE customer SET seen = 1 WHERE id IN (2, 3)$$, $$SELECT 'decides ' || rowbranch.resolve(THERE, 'refused')$$, 'SELECT decided(THERE)', $$SELECT rowbranch.resolve(THERE, 'undecided')$$);

\echo == with the two rows as they were shown
CREATE FUNCTION said_of_the_rows(giver text, word text, id_said integer, session_row jsonb, branch_row jsonb) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM rowbranch.resolve(giver, 'customer', jsonb_build_object('id', id_said), word, session_row, branch_row);
    RETURN word;
END
$$;
CREATE FUNCTION with_the_rows(there text, here text, id_said integer, later text, word text DEFAULT 'refused') RETURNS SETOF text LANGUAGE sql AS $$
    SELECT in_both_ways('there: ' || there, 'here: ' || here,
        format($a$here: CREATE TEMP TABLE shown ON COMMIT DROP AS SELECT to_jsonb(c) AS session_row, NULL::jsonb AS branch_row FROM (VALUES (1)) AS one LEFT JOIN shop.customer c ON c.id = %s$a$, id_said),
        format('there: UPDATE shown SET branch_row = (SELECT to_jsonb(c) FROM shop.customer c WHERE c.id = %s)', id_said), later,
        format('SELECT said_of_the_rows(THERE, %L, %s, session_row, branch_row) FROM shown', word, id_said), 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()')
$$;
\echo of a row in no conflict, and where one of the two is another one now
SELECT with_the_rows($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SELECT rows_here()', 1, 'here: SELECT rows_here()');
SELECT with_the_rows($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SELECT rows_here()', 1, $$there: UPDATE customer SET email = 'mended' WHERE id = 1$$);
SELECT with_the_rows($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SELECT rows_here()', 1, $$here: UPDATE customer SET city = 'here' WHERE id = 1$$);
SELECT with_the_rows($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SELECT rows_here()', 1, $$there: UPDATE customer SET email = 'old' WHERE id = 1$$);
\echo of one that was inserted or deleted there
SELECT with_the_rows($$INSERT INTO customer VALUES (10, 'there', 'BAD')$$, 'SELECT rows_here()', 10, 'here: SELECT rows_here()');
SELECT with_the_rows($$DELETE FROM customer WHERE id = 1$$, 'SELECT rows_here()', 1, 'here: SELECT rows_here()');
\echo of one in conflict
SELECT with_the_rows($$UPDATE customer SET city = 'there', email = 'BAD' WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$, 1, 'here: SELECT rows_here()');
SELECT with_the_rows($$UPDATE customer SET city = 'there', email = 'BAD' WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$, 1, $$here: UPDATE customer SET city = 'here again' WHERE id = 1$$);
\echo 'mine' of a row in no conflict
SELECT with_the_rows($$UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SELECT rows_here()', 1, 'here: SELECT rows_here()', 'mine');

\echo == a row that others reference, and one that references another
CREATE TABLE orders (id integer PRIMARY KEY, customer integer REFERENCES customer ON DELETE CASCADE, note text);
INSERT INTO orders VALUES (1, 1, 'old'), (2, 2, 'old');
SELECT rowbranch.enable('orders');
CREATE FUNCTION orders_here() RETURNS text LANGUAGE sql AS $$
    SELECT 'orders ' || coalesce(string_agg(concat_ws(' ', id, 'of', customer, note), ', ' ORDER BY id), 'none') FROM orders
$$;
\set refuses_the_order 'SELECT ''refused'' FROM rowbranch.resolve(THERE, ''orders'', ''{"id": 1}'', ''refused'')'
\echo the deletion of a row that others reference
SELECT before_and_after($$DELETE FROM customer WHERE id = 1$$, 'SELECT 1', $$SELECT said(THERE, 'refused', 1)$$, 'SELECT decided(THERE)', $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, 'SELECT orders_here()');
SELECT before_and_after($$DELETE FROM customer WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$, $$SELECT said(THERE, 'refused', 1)$$, 'SELECT decided(THERE)', $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'orders', '{"id": 1}', 'refused')$$, 'SELECT decided(THERE)',
                        $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, 'SELECT orders_here()');
\echo an inserted row that others reference
SELECT before_and_after($$WITH c AS (INSERT INTO customer VALUES (10, 'there', 'BAD') RETURNING id) INSERT INTO orders SELECT 10, 10, 'there'$$, 'SELECT 1', $$SELECT said(THERE, 'refused', 10)$$, $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$,
                        $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'orders', '{"id": 10}', 'refused')$$, 'SELECT orders_here()');
\echo a row that references one the merge deletes
SELECT before_and_after($$DELETE FROM customer WHERE id = 1$$, 'SELECT 1', :'refuses_the_order', 'SELECT decided(THERE)', $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, $$SELECT said(THERE, 'refused', 1)$$, $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, 'SELECT orders_here()');
\echo a row that references one in conflict, changed on one side and on both
SELECT before_and_after($$WITH c AS (UPDATE customer SET city = 'there' WHERE id = 1 RETURNING id) UPDATE orders SET note = 'BAD', customer = 2 WHERE id = 1$$, $$UPDATE customer SET city = 'here' WHERE id = 1$$, :'refuses_the_order', $$SELECT said(THERE, 'mine', 1)$$, 'SELECT decided(THERE)',
                        $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, 'SELECT orders_here()');
SELECT before_and_after($$UPDATE orders SET note = 'BAD', customer = 2 WHERE id = 1$$, $$UPDATE orders SET note = 'here' WHERE id = 1$$, :'refuses_the_order', 'SELECT decided(THERE)', $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, 'SELECT orders_here()');
\echo one that only the deletion here of the row it references took along
SELECT in_both_ways($$there: UPDATE customer SET email = 'BAD' WHERE id = 1$$, $$here: DELETE FROM customer WHERE id = 1$$, 'SELECT decided(THERE)', $$SELECT 'decides ' || rowbranch.resolve(THERE, 'refused')$$, 'SELECT decided(THERE)', 'SELECT rowbranch.merge_from(THERE)', 'SELECT rows_here()', 'SELECT orders_here()');
\echo a row taken from there is left as it is where a refused one is gone
SELECT in_both_ways($$there: UPDATE orders SET customer = 3, note = 'BAD' WHERE id IN (1, 2)$$, 'here: UPDATE orders SET customer = 4 WHERE id = 1', $$SELECT 'taken' FROM rowbranch.resolve(THERE, 'orders', '{"id": 1}', 'theirs')$$,
                    $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'orders', '{"id": 2}', 'refused')$$, $$there: UPDATE orders SET customer = 2, note = 'old' WHERE id = 2$$, 'there: SELECT rowbranch.merge_from(TAKER)',
                    'SELECT concat_ws('' '', pk, CASE WHEN is_written_back THEN ''taken'' ELSE ''refused'' END, CASE WHEN seen_image IS NULL THEN ''as it was'' ELSE ''matches no row'' END) FROM rowbranch.decisions ORDER BY pk');
\echo one that got another key there, with the rows that follow it
CREATE TABLE shelf (id integer PRIMARY KEY, number integer UNIQUE, note text);
CREATE TABLE book (id integer PRIMARY KEY, shelf integer REFERENCES shelf (number) ON UPDATE CASCADE);
INSERT INTO shelf VALUES (1, 1, 'old');
INSERT INTO book VALUES (1, 1);
SELECT rowbranch.enable('shelf'), rowbranch.enable('book');
SELECT before_and_after($$UPDATE shelf SET number = 10, note = 'BAD' WHERE id = 1$$, $$UPDATE shelf SET note = 'here' WHERE id = 1$$, $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'shelf', '{"id": 1}', 'refused')$$, 'SELECT decided(THERE)',
                        $$SELECT 'takes ' || rowbranch.merge_from(THERE)$$, $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'book', '{"id": 1}', 'refused')$$, $$SELECT concat('shelf ', s.number, ' ', s.note, ', book in ', b.shelf) FROM shelf s, book b$$);
SELECT in_both_ways('there: UPDATE shelf SET number = 10 WHERE id = 1', $$SELECT 'refused' FROM rowbranch.resolve(THERE, 'shelf', '{"id": 1}', 'refused')$$, $$there: UPDATE shelf SET note = 'again' WHERE id = 1$$, $$SELECT 'mine' FROM rowbranch.resolve(THERE, 'shelf', '{"id": 1}', 'mine')$$, 'SELECT decided(THERE)');

\echo == a role refuses what it may write
CREATE ROLE regress_rb_clerk;
GRANT USAGE ON SCHEMA shop, rowbranch TO regress_rb_clerk;
GRANT SELECT, UPDATE (city) ON customer TO regress_rb_clerk;
GRANT SELECT ON orders TO regress_rb_clerk;
GRANT EXECUTE ON FUNCTION rowbranch.conflicts_from(text), rowbranch.decided_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve(text, text) TO regress_rb_clerk;
SELECT in_both_ways($$there: UPDATE customer SET city = 'there' WHERE id <= 2$$, $$there: UPDATE customer SET email = 'BAD' WHERE id = 1$$, 'SET LOCAL ROLE regress_rb_clerk', $$SELECT said(THERE, 'refused', 1)$$, $$SELECT said(THERE, 'refused', 2)$$, 'RESET ROLE', $$here: UPDATE customer SET city = 'here' WHERE id = 1$$,
                    'SET LOCAL ROLE regress_rb_clerk', $$SELECT said(THERE, 'refused', 1)$$, $$SELECT rowbranch.resolve(THERE, 'refused')$$, $$SELECT said(THERE, 'mine', 1)$$, 'SELECT decided(THERE)', 'RESET ROLE');
DROP OWNED BY regress_rb_clerk;
DROP ROLE regress_rb_clerk;

\echo == beside a write of another session
SELECT '/tmp/rowbranch_refused_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
\setenv ASIDE 'answer=$ROWBRANCH_SCRATCH.$1; shift; psql -X -q -At -v VERBOSITY=terse "$@" > $answer.part 2>&1; mv $answer.part $answer'
\setenv ANSWER 'for i in $(seq 200); do test -e $ROWBRANCH_SCRATCH.$1 && break; sleep 0.1; done; echo "$1: $(cat $ROWBRANCH_SCRATCH.$1)"; rm -f $ROWBRANCH_SCRATCH.$1'
CREATE FUNCTION is_waited_for() RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    FOR attempt IN 1..200 LOOP
        IF EXISTS (SELECT 1 FROM pg_locks WHERE NOT granted AND locktype IN ('transactionid', 'relation')) THEN
            RETURN true;
        END IF;
        PERFORM pg_sleep(0.05);
    END LOOP;
    RETURN false;
END
$$;
SET rowbranch.branch = 'b';
UPDATE customer SET city = 'there', email = 'BAD' WHERE id <= 4;
RESET rowbranch.branch;
SELECT old_row AS good, new_row AS bad FROM rowbranch.diff('b') WHERE pk = '{"id": 4}' \gset
\echo committed between the look and the refusal
\! psql -X -q -c "UPDATE shop.customer SET city = 'here' WHERE id IN (1, 4)"
SELECT said('b', 'refused', 1);
SELECT rowbranch.resolve('b', 'customer', '{"id": 4}', 'refused', :'good', :'bad');
SELECT rowbranch.resolve('b', 'customer', '{"id": 4}', 'refused', jsonb_set(:'good', '{city}', '"here"'), :'bad');
\echo open while the row is refused, and committed after
BEGIN;
UPDATE customer SET city = 'here' WHERE id = 2;
\! psql -X -q -At -v VERBOSITY=terse -c "SELECT 'refused' FROM rowbranch.resolve('b', 'shop.customer', '{\"id\": 2}', 'refused')"
COMMIT;
\echo committed while the call waits
BEGIN;
SELECT said('b', 'refused', 3);
UPDATE customer SET city = 'here' WHERE id = 3;
\! sh -c "$ASIDE" - refuses -c "SELECT 'refused' FROM rowbranch.resolve('b', 'shop.customer', '{\"id\": 3}', 'refused')" &
SELECT is_waited_for();
COMMIT;
\! sh -c "$ANSWER" - refuses
SELECT decided('b');
SELECT rowbranch.merge('b');
SELECT id, city, email FROM customer WHERE id <= 4 ORDER BY id;

SELECT rowbranch.drop_branch('b'), count(*) FROM rowbranch.decisions;
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA shop CASCADE;
