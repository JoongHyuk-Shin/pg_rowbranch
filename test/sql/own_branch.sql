\set SHOW_CONTEXT never
\set admin :USER
CREATE TABLE accounts (id int PRIMARY KEY, owner text, balance int);
INSERT INTO accounts VALUES (1, 'Ana', 90), (3, 'cy', 75);

\echo == what the README shows
SELECT rowbranch.enable('accounts');
SELECT rowbranch.create_branch('agent1');
CREATE ROLE agent LOGIN;
GRANT SELECT, INSERT, UPDATE, DELETE ON accounts TO agent;
SELECT rowbranch.bind_role('agent', 'agent1');
ALTER ROLE agent SET rowbranch.branch = 'agent1';
\c - agent
SHOW rowbranch.branch;
UPDATE accounts SET balance = 0 WHERE id = 3;
\copy accounts FROM PROGRAM 'echo 5,eve,10' (FORMAT csv)
SET rowbranch.branch = 'main';
UPDATE accounts SET balance = 0 WHERE id = 1;
\copy accounts FROM /dev/null
SELECT * FROM accounts ORDER BY id;
\c - :admin
SELECT * FROM rowbranch.bound_roles();
SELECT * FROM accounts ORDER BY id;
SELECT pk, op, new_row FROM rowbranch.diff('agent1') ORDER BY pk;
SELECT rowbranch.merge('agent1');
SELECT * FROM accounts ORDER BY id;

\set VERBOSITY terse
CREATE TABLE wares (id integer, n integer);
CREATE TABLE wares_on_hand () INHERITS (wares);
CREATE TABLE stock (PRIMARY KEY (id)) INHERITS (wares_on_hand);
CREATE TABLE parcel (id integer PRIMARY KEY, stock_id integer REFERENCES stock ON DELETE CASCADE);
CREATE TABLE brand (id integer PRIMARY KEY, label text);
CREATE TABLE kind (id integer PRIMARY KEY);
CREATE TABLE maker (id integer PRIMARY KEY);
CREATE TABLE line (id integer PRIMARY KEY, maker_id integer REFERENCES maker ON DELETE CASCADE ON UPDATE SET NULL) PARTITION BY RANGE (id);
CREATE TABLE line_1 PARTITION OF line FOR VALUES FROM (0) TO (100);
CREATE TABLE plant (id integer PRIMARY KEY);
CREATE TABLE plant_abroad (PRIMARY KEY (id)) INHERITS (plant);
CREATE TABLE goods (id integer PRIMARY KEY, brand_id integer REFERENCES brand ON DELETE CASCADE ON UPDATE CASCADE,
    line_id integer REFERENCES line ON DELETE SET NULL, kind_id integer DEFAULT 2 REFERENCES kind ON DELETE SET DEFAULT,
    plant_id integer REFERENCES plant_abroad ON DELETE CASCADE ON UPDATE SET NULL);
INSERT INTO stock VALUES (1, 1), (2, 2), (3, 3);
INSERT INTO parcel VALUES (1, 1), (2, 2);
INSERT INTO brand VALUES (1, 'a'), (2, 'b');
INSERT INTO kind VALUES (1), (2);
INSERT INTO maker VALUES (1), (2);
INSERT INTO line VALUES (1, 1);
INSERT INTO plant VALUES (1);
INSERT INTO plant_abroad VALUES (2);
INSERT INTO goods VALUES (1, 1, NULL, NULL, NULL), (2, NULL, 1, NULL, NULL), (3, NULL, NULL, 1, NULL), (4, NULL, NULL, NULL, 2);
SELECT rowbranch.enable('stock'), rowbranch.enable('parcel'), rowbranch.enable('goods');
SELECT rowbranch.create_branch('other'), rowbranch.create_branch('untouched'), rowbranch.create_tag('kept');
GRANT SELECT, INSERT, UPDATE, DELETE ON stock, parcel, goods, brand, kind, maker, line, line_1, plant TO agent;
GRANT USAGE ON SCHEMA rowbranch TO agent;

CREATE FUNCTION rows_of(branch text) RETURNS text
LANGUAGE plpgsql SET rowbranch.branch = 'main' AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', branch, true);
    RETURN concat_ws(' / ', (SELECT string_agg(s::text, ' ' ORDER BY id) FROM stock s), (SELECT string_agg(p::text, ' ' ORDER BY id) FROM parcel p),
                     (SELECT string_agg(i::text, ' ' ORDER BY id) FROM goods i));
END
$$;
CREATE FUNCTION rows_elsewhere() RETURNS text
LANGUAGE sql AS $$ SELECT string_agg(b || ': ' || rows_of(b), E'\n' ORDER BY b) FROM unnest(ARRAY['kept', 'main', 'other', 'untouched']) b $$;
CREATE TABLE at_first AS SELECT rows_elsewhere() AS rows;
SELECT rows FROM at_first;

CREATE FUNCTION tried(session text, statement text, is_bound boolean DEFAULT true, writer name DEFAULT 'agent') RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    answer text;
    written bigint;
BEGIN
    IF NOT is_bound THEN
        PERFORM rowbranch.unbind_role('agent');
    END IF;
    PERFORM set_config('rowbranch.branch', session, true);
    PERFORM set_config('role', writer, true);
    BEGIN
        EXECUTE statement;
        GET DIAGNOSTICS written = ROW_COUNT;
        answer := written || ' rows';
    EXCEPTION WHEN OTHERS THEN
        answer := SQLSTATE;
    END;
    PERFORM set_config('role', 'none', true);
    RAISE EXCEPTION USING ERRCODE = 'ZZ001', MESSAGE = answer || CASE WHEN rows_elsewhere() <> (SELECT rows FROM at_first) THEN ', changed' ELSE '' END;
EXCEPTION WHEN SQLSTATE 'ZZ001' THEN
    RETURN SQLERRM;
END
$$;
CREATE FUNCTION to_own() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN PERFORM set_config('rowbranch.branch', 'agent1', true); RETURN 1; END $$;
CREATE FUNCTION to_own_by_set() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN SET LOCAL rowbranch.branch = 'agent1'; RETURN 1; END $$;
CREATE FUNCTION to_own_by_execute() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN EXECUTE 'SET LOCAL rowbranch.branch = agent1'; RETURN 1; END $$;
CREATE FUNCTION to_own_by_the_view() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN UPDATE pg_settings SET setting = 'agent1' WHERE name = 'rowbranch.branch'; RETURN 1; END $$;
CREATE FUNCTION to_own_and_read() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN PERFORM set_config('rowbranch.branch', 'agent1', true); RETURN (SELECT count(*) FROM stock); END $$;
CREATE FUNCTION to_branch(branch text) RETURNS integer LANGUAGE plpgsql IMMUTABLE AS $$ BEGIN PERFORM set_config('rowbranch.branch', branch, true); RETURN 9; END $$;
CREATE FUNCTION write_after_leaving(branch text) RETURNS integer LANGUAGE plpgsql SET rowbranch.branch = 'agent1' AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', branch, true);
    INSERT INTO stock SELECT 9, 9 FROM set_config('rowbranch.branch', 'agent1', true);
    RETURN 1;
END
$$;
CREATE FUNCTION to_own_in_a_trigger() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM set_config('rowbranch.branch', 'agent1', true); RETURN NEW; END $$;
CREATE TABLE notes (id integer);
CREATE TRIGGER to_own BEFORE INSERT ON notes FOR EACH ROW EXECUTE FUNCTION to_own_in_a_trigger();
GRANT INSERT, SELECT ON notes TO agent;
CREATE VIEW stock_of_the_role AS SELECT * FROM stock;
ALTER VIEW stock_of_the_role OWNER TO agent;
CREATE VIEW two_of_the_role AS SELECT * FROM stock;
SET regress.next_branch = 'agent1';
CREATE RULE two AS ON INSERT TO two_of_the_role DO INSTEAD (SELECT set_config('rowbranch.branch', current_setting('regress.next_branch'), true); INSERT INTO stock VALUES (new.id, new.n));
ALTER VIEW two_of_the_role OWNER TO agent;
CREATE FUNCTION look() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM count(*) FROM stock; RETURN NULL; END $$;
CREATE TRIGGER "A look before the action" AFTER DELETE ON brand FOR EACH ROW EXECUTE FUNCTION look();

\echo == ways to write elsewhere: on main with no binding, then bound, on main and on another branch
CREATE TABLE ways (nth serial, statement text);
INSERT INTO ways (statement) VALUES
    ($$INSERT INTO stock VALUES (9, 9)$$),
    ($$UPDATE stock SET n = 9 WHERE id = 1$$),
    ($$DELETE FROM stock WHERE id = 1$$),
    ($$INSERT INTO stock VALUES (1, 9) ON CONFLICT (id) DO UPDATE SET n = excluded.n$$),
    ($$INSERT INTO stock VALUES (1, 9) ON CONFLICT DO NOTHING$$),
    ($$MERGE INTO stock USING (VALUES (1)) s(id) ON stock.id = s.id WHEN MATCHED THEN DELETE$$),
    ($$SELECT id FROM stock WHERE id = 1 FOR UPDATE$$),
    ($$SELECT id FROM stock WHERE id = 1 FOR KEY SHARE$$),
    ($$EXPLAIN UPDATE stock SET n = 9$$),
    ($$INSERT INTO stock SELECT 9, 9 FROM set_config('rowbranch.branch', 'agent1', true)$$),
    ($$INSERT INTO stock SELECT 9, 9 FROM set_config('rowbranch.branch', 'agent1', false)$$),
    ($$WITH w AS MATERIALIZED (SELECT set_config('rowbranch.branch', 'agent1', true) AS s) INSERT INTO stock SELECT 9, length(s) FROM w$$),
    ($$INSERT INTO stock VALUES (9, length(set_config('rowbranch.branch', 'agent1', true)))$$),
    ($$INSERT INTO stock VALUES (9, length(set_config('rowbranch.branch', 'agent1', true))) RETURNING set_config('rowbranch.branch', 'main', true)$$),
    ($$INSERT INTO stock VALUES (length(set_config('rowbranch.branch', 'agent1', true)) - 5, 9) ON CONFLICT (id) DO UPDATE SET n = excluded.n$$),
    ($$INSERT INTO stock VALUES (9, to_own())$$),
    ($$INSERT INTO stock VALUES (9, to_own_by_set())$$),
    ($$INSERT INTO stock VALUES (9, to_own_by_execute())$$),
    ($$INSERT INTO stock VALUES (9, to_own_by_the_view())$$),
    ($$INSERT INTO stock VALUES (9, to_own_and_read())$$),
    ($$INSERT INTO stock VALUES (9, to_branch('agent1'))$$),
    ($$INSERT INTO stock VALUES (9, to_branch('agent1')) RETURNING to_branch('main')$$),
    ($$UPDATE stock SET n = 9 WHERE set_config('rowbranch.branch', 'agent1', true) = 'agent1'$$),
    ($$UPDATE stock SET n = 9 WHERE id = (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5)$$),
    ($$UPDATE stock SET n = 9 FROM set_config('rowbranch.branch', 'agent1', true) s WHERE id = length(s) - 5$$),
    ($$UPDATE stock SET n = 9 FROM (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5 AS k) s, LATERAL (SELECT s.k OFFSET 0) l WHERE id = l.k$$),
    ($$UPDATE stock SET n = p.id + 5 FROM parcel p, set_config('rowbranch.branch', 'agent1', true) s WHERE p.stock_id = stock.id AND s = 'agent1'$$),
    ($$DELETE FROM stock USING parcel p, set_config('rowbranch.branch', 'agent1', true) s WHERE p.stock_id = stock.id AND s = 'agent1'$$),
    ($$DELETE FROM stock WHERE id = (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5)$$),
    ($$DELETE FROM stock USING (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5 AS k OFFSET 0) s WHERE id = s.k$$),
    ($$MERGE INTO stock USING (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5 AS k OFFSET 0) s ON stock.id = s.k WHEN MATCHED THEN UPDATE SET n = 9$$),
    ($$WITH w AS (DELETE FROM stock USING (SELECT length(set_config('rowbranch.branch', 'agent1', true)) - 5 AS k OFFSET 0) s WHERE id = s.k RETURNING id) SELECT * FROM w$$),
    ($$WITH w AS (INSERT INTO notes VALUES (1) RETURNING id) INSERT INTO stock SELECT 9, id FROM w$$),
    ($$INSERT INTO stock_of_the_role SELECT 9, 9 FROM set_config('rowbranch.branch', 'agent1', true)$$),
    ($$INSERT INTO two_of_the_role VALUES (9, 9)$$),
    ($$SELECT write_after_leaving('main')$$),
    ($$SELECT write_after_leaving('other')$$),
    ($$DO 'DECLARE r record; BEGIN FOR r IN UPDATE stock SET n = 9 RETURNING id LOOP PERFORM to_own(); END LOOP; END'$$);
SELECT statement, tried('main', statement, false) AS not_bound, tried('main', statement) AS on_main, tried('other', statement) AS on_other FROM ways ORDER BY nth;

\echo == a statement in which the role goes back to its own setting
\c - agent
CREATE FUNCTION pg_temp.run(command text) RETURNS integer LANGUAGE plpgsql AS $$ BEGIN EXECUTE command; RETURN 1; END $$;
SET rowbranch.branch = 'main';
INSERT INTO stock VALUES (9, pg_temp.run('RESET rowbranch.branch'));
INSERT INTO stock VALUES (9, pg_temp.run('RESET ALL'));
INSERT INTO stock SELECT 9, 9 FROM set_config('rowbranch.branch', NULL, false);
SHOW rowbranch.branch;

\echo == a statement kept prepared, and a cursor: each is judged by the branch it is planned for
SET plan_cache_mode = force_generic_plan;
SET rowbranch.branch = 'agent1';
PREPARE raise_n(integer) AS UPDATE stock SET n = n + $1 WHERE id = 1 RETURNING n;
EXECUTE raise_n(1);
SET rowbranch.branch = 'main';
EXECUTE raise_n(1);
SET rowbranch.branch = 'other';
EXECUTE raise_n(1);
SET rowbranch.branch = 'agent1';
EXECUTE raise_n(1);
BEGIN;
SET LOCAL rowbranch.branch = 'main';
DECLARE locked CURSOR FOR SELECT id FROM stock FOR UPDATE;
ROLLBACK;
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO line VALUES (2, 2);
SAVEPOINT s;
\copy stock FROM /dev/null
ROLLBACK TO s;
DELETE FROM line WHERE id = 2;
ROLLBACK;
\c - :admin

\echo == who is bound: a session that took the role, a role with its privileges, and one with those of two bound roles
CREATE ROLE regress_rb_pool LOGIN NOINHERIT;
CREATE ROLE regress_rb_mate;
CREATE ROLE regress_rb_second;
GRANT agent TO regress_rb_pool, regress_rb_mate;
GRANT SELECT, UPDATE ON stock TO regress_rb_pool;
SELECT tried('main', 'UPDATE stock SET n = 9 WHERE id = 1', true, 'regress_rb_pool') AS without_the_privileges;
\c - regress_rb_pool
SET ROLE agent;
UPDATE stock SET n = 9 WHERE id = 1;
INSERT INTO stock SELECT 9, 9 FROM set_config('rowbranch.branch', 'agent1', false);
SET rowbranch.branch = 'agent1';
UPDATE stock SET n = n + 1 WHERE id = 1 RETURNING n;
\c - :admin
SELECT session, tried(session, 'UPDATE stock SET n = 9 WHERE id = 1', true, 'regress_rb_mate') FROM unnest(ARRAY['main', 'other', 'agent1']) session;
SELECT rowbranch.bind_role('regress_rb_second', 'other');
GRANT regress_rb_second TO regress_rb_mate;
SELECT session, tried(session, 'UPDATE stock SET n = 9 WHERE id = 1', true, 'regress_rb_mate') FROM unnest(ARRAY['main', 'other', 'agent1']) session;

\echo == what the role is granted beside its tables does not take it further
GRANT TRUNCATE ON stock, parcel, brand, goods, notes TO agent;
SELECT statement, tried('main', statement, false) AS not_bound, tried('main', statement) AS on_main, tried('other', statement) AS on_other, tried('agent1', statement) AS on_its_own
  FROM unnest(ARRAY['TRUNCATE stock, parcel', 'TRUNCATE brand CASCADE', 'TRUNCATE notes']) statement;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text), rowbranch.drop_branch(text), rowbranch.create_branch(text, text), rowbranch.create_tag(text), rowbranch.drop_tag(text),
    rowbranch.bind_role(regrole, text), rowbranch.unbind_role(regrole), rowbranch.unbind_role_by_name(name), rowbranch.merge_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.diff(text) TO agent;
SELECT statement, tried('main', statement) AS on_main, tried('agent1', statement) AS on_its_own
  FROM unnest(ARRAY[
    $$SELECT rowbranch.merge('agent1')$$, $$SELECT rowbranch.merge('untouched')$$, $$SELECT rowbranch.drop_branch('untouched')$$,
    $$SELECT rowbranch.create_branch('mine', 'agent1')$$, $$SELECT rowbranch.create_tag('mine')$$, $$SELECT rowbranch.drop_tag('kept')$$,
    $$SELECT rowbranch.prune()$$, $$SELECT rowbranch.bind_role('agent', 'main')$$, $$SELECT rowbranch.unbind_role('agent')$$, $$SELECT rowbranch.unbind_role_by_name('agent')$$,
    $$SELECT rowbranch.merge_from('main')$$, $$SELECT rowbranch.resolve('other', 'stock', '{"id": 1}', 'session')$$, $$SELECT * FROM rowbranch.diff('other')$$]) statement;
SET ROLE agent;
SELECT rowbranch.merge('agent1');
SELECT rowbranch.merge_from('main');
RESET ROLE;
BEGIN;
ALTER TABLE parcel OWNER TO agent;
SET LOCAL ROLE agent;
SELECT rowbranch.prune('parcel');
ROLLBACK;
GRANT pg_read_all_data, pg_write_all_data TO agent;
SELECT tried('main', 'DELETE FROM rowbranch.role_bindings') AS the_list, tried('main', format('DELETE FROM rowbranch_storage.layer_%s', 'stock'::regclass::oid)) AS rows_of_branches;
REVOKE pg_read_all_data, pg_write_all_data FROM agent;
SELECT format('rowbranch_storage.layer_%s', 'stock'::regclass::oid) AS layer \gset
GRANT USAGE ON SCHEMA rowbranch_storage TO agent;
GRANT TRUNCATE ON rowbranch.role_bindings, :layer TO agent;
SELECT tried('main', 'TRUNCATE rowbranch.role_bindings') AS the_list, tried('agent1', 'TRUNCATE ' || :'layer') AS rows_of_branches;
REVOKE USAGE ON SCHEMA rowbranch_storage FROM agent;
REVOKE TRUNCATE ON rowbranch.role_bindings, :layer FROM agent;

\echo == what a role is told that is held by the bindings of others, of two and then of one
\set VERBOSITY default
SET ROLE regress_rb_mate;
UPDATE stock SET n = 9 WHERE id = 1;
SELECT rowbranch.merge('agent1');
SELECT rowbranch.merge_from('main');
RESET ROLE;
REVOKE regress_rb_second FROM regress_rb_mate;
SET ROLE regress_rb_mate;
UPDATE stock SET n = 9 WHERE id = 1;
SELECT rowbranch.merge('agent1');
SELECT rowbranch.merge_from('main');
RESET ROLE;
\set VERBOSITY terse

\echo == a table that is not enabled and has an enabled one under it
CREATE VIEW wares_of_the_role AS SELECT * FROM wares;
ALTER VIEW wares_of_the_role OWNER TO agent;
GRANT SELECT, INSERT, UPDATE, DELETE ON wares TO agent;
SELECT statement, tried('main', statement, false) AS not_bound, tried('main', statement) AS on_main FROM unnest(ARRAY[
    $$UPDATE wares SET n = 9 WHERE id = 1$$, $$DELETE FROM wares WHERE id = 3$$, $$SELECT id FROM wares WHERE id = 1 FOR UPDATE$$, $$DELETE FROM wares_of_the_role WHERE id = 3$$,
    $$MERGE INTO wares USING (VALUES (3)) s(id) ON wares.id = s.id WHEN MATCHED THEN DELETE$$, $$INSERT INTO wares VALUES (9, 9)$$, $$UPDATE ONLY wares SET n = 9$$, $$SELECT count(*) FROM wares$$]) statement;
SET ROLE agent;
UPDATE wares SET n = 9 WHERE id = 1;
RESET ROLE;

\echo == a table that is not enabled: the action of its foreign key does not write an enabled one
SELECT statement, tried('main', statement, false) AS not_bound, tried('main', statement) AS on_main, tried('agent1', statement) AS on_its_own FROM unnest(ARRAY[
    $$DELETE FROM brand WHERE id = 1$$, $$UPDATE brand SET id = 7 WHERE id = 1$$, $$WITH gone AS (DELETE FROM brand WHERE id = 1 RETURNING id) SELECT * FROM gone$$,
    $$DELETE FROM kind WHERE id = 1$$, $$DELETE FROM maker WHERE id = 1$$, $$DELETE FROM line$$, $$DELETE FROM line_1$$,
    $$DELETE FROM plant WHERE id = 2$$, $$UPDATE plant SET id = 3 WHERE id = 2$$, $$DELETE FROM plant WHERE id = 1$$, $$DELETE FROM ONLY plant$$,
    $$UPDATE maker SET id = 3 WHERE id = 1$$, $$DELETE FROM maker WHERE id = 2$$, $$UPDATE brand SET label = 'z'$$, $$INSERT INTO brand VALUES (3, 'c')$$]) statement;
SET ROLE agent;
DELETE FROM brand WHERE id = 1;
RESET ROLE;

\echo == a view and a function of another role: that role is asked
CREATE VIEW stock_of_the_owner AS SELECT * FROM stock;
GRANT UPDATE, SELECT ON stock_of_the_owner TO agent;
CREATE VIEW brand_of_the_owner AS SELECT * FROM brand;
GRANT DELETE, SELECT ON brand_of_the_owner TO agent;
CREATE FUNCTION write_as_the_owner() RETURNS integer LANGUAGE sql SECURITY DEFINER AS $$ UPDATE stock SET n = 9 WHERE id = 2 RETURNING 1 $$;
SELECT statement, tried('main', statement)
  FROM unnest(ARRAY['UPDATE stock_of_the_owner SET n = 9 WHERE id = 2', 'DELETE FROM brand_of_the_owner WHERE id = 1', 'SELECT write_as_the_owner()',
    'WITH gone AS (DELETE FROM brand WHERE id = 1 RETURNING id) SELECT s.id FROM stock_of_the_owner s, gone']) statement;
ALTER TABLE goods OWNER TO agent;
SELECT tried('main', 'DELETE FROM brand_of_the_owner WHERE id = 1') AS the_role_has_the_table_of_the_key;
ALTER TABLE goods OWNER TO CURRENT_USER;
CREATE TABLE ruled (id integer);
CREATE RULE delete_too AS ON INSERT TO ruled DO ALSO DELETE FROM brand WHERE id = 1;
GRANT INSERT ON ruled TO agent;
SELECT statement, tried('main', statement, false) AS not_bound, tried('main', statement) AS bound
  FROM unnest(ARRAY['INSERT INTO ruled VALUES (1)', 'WITH gone AS (DELETE FROM brand_of_the_owner WHERE id = 1 RETURNING id) INSERT INTO notes SELECT id FROM gone']) statement;
SELECT tried('main', 'DELETE FROM brand USING stock_of_the_role s WHERE brand.id = 1 AND s.id = 1', true, current_user) AS another_role_reads_as_the_bound_one;

\echo == what a foreign key action sets off is asked of the role of the statement, whoever owns the tables: the row deleted by the action, then by the role itself, then with no binding
CREATE ROLE regress_rb_keeper;
CREATE TABLE stand (id integer PRIMARY KEY);
CREATE TABLE book (id integer PRIMARY KEY, stand_id integer REFERENCES stand ON DELETE CASCADE);
CREATE TABLE page (id integer PRIMARY KEY, book_id integer REFERENCES book ON DELETE CASCADE);
CREATE TABLE tally (id integer PRIMARY KEY, book_id integer REFERENCES book ON DELETE SET NULL);
INSERT INTO stand VALUES (1), (2);
INSERT INTO book VALUES (1, 1), (2, 2);
INSERT INTO page VALUES (1, 1);
INSERT INTO tally VALUES (1, 1);
CREATE FUNCTION run_it() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN EXECUTE TG_ARGV[0]; RETURN coalesce(NEW, OLD); END $$;
CREATE FUNCTION run_it_in_a_schema() RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$ BEGIN EXECUTE TG_ARGV[0]; RETURN coalesce(NEW, OLD); END $$;
CREATE FUNCTION run_it_as_the_keeper() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN EXECUTE TG_ARGV[0]; RETURN coalesce(NEW, OLD); END $$;
CREATE FUNCTION delete_as_the_keeper(book integer) RETURNS void LANGUAGE sql SECURITY DEFINER AS $$ DELETE FROM stand WHERE id = book $$;
CREATE FUNCTION fire_as_the_keeper() RETURNS void LANGUAGE sql SECURITY DEFINER AS $$ SET CONSTRAINTS ALL IMMEDIATE $$;
CREATE FUNCTION lock_stock() RETURNS SETOF integer LANGUAGE sql AS $$ SELECT id FROM stock FOR UPDATE $$;
CREATE FUNCTION fail_as_the_owner() RETURNS integer LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN RETURN 1 / 0; END $$;
ALTER FUNCTION run_it_as_the_keeper OWNER TO regress_rb_keeper;
ALTER FUNCTION delete_as_the_keeper OWNER TO regress_rb_keeper;
ALTER FUNCTION fire_as_the_keeper OWNER TO regress_rb_keeper;
ALTER TABLE stand OWNER TO regress_rb_keeper;
ALTER TABLE book OWNER TO regress_rb_keeper;
ALTER TABLE page OWNER TO regress_rb_keeper;
ALTER TABLE tally OWNER TO regress_rb_keeper;
GRANT SELECT, UPDATE, TRUNCATE ON stock, parcel TO regress_rb_keeper;
GRANT SELECT, UPDATE ON stock_of_the_owner TO regress_rb_keeper;
GRANT SELECT, DELETE ON brand TO regress_rb_keeper;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_keeper;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text) TO regress_rb_keeper;
GRANT SELECT, DELETE ON stand, book TO agent;
CREATE FUNCTION set_off(function_name text, trigger_of text, command text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    answers text;
BEGIN
    EXECUTE format('CREATE TRIGGER set_off %s FOR EACH ROW EXECUTE FUNCTION %I(%L)', trigger_of, function_name, command);
    answers := concat_ws(' / ', tried('main', 'DELETE FROM stand WHERE id = 1'), tried('main', 'DELETE FROM book WHERE id = 1'), tried('main', 'DELETE FROM stand WHERE id = 1', false));
    EXECUTE format('DROP TRIGGER set_off ON %I', split_part(trigger_of, ' ON ', 2));
    RETURN answers;
END
$$;
SELECT f AS function, t AS trigger, c AS command, set_off(f, t, c) FROM (VALUES
    ('run_it', 'AFTER DELETE ON book', 'UPDATE stock SET n = 9'), ('run_it', 'BEFORE DELETE ON book', 'UPDATE stock SET n = 9'),
    ('run_it', 'AFTER DELETE ON page', 'UPDATE stock SET n = 9'), ('run_it', 'AFTER UPDATE ON tally', 'UPDATE stock SET n = 9'),
    ('run_it_in_a_schema', 'AFTER DELETE ON book', 'UPDATE stock SET n = 9'),
    ('run_it_as_the_keeper', 'AFTER DELETE ON book', 'UPDATE stock SET n = 9'), ('run_it_as_the_keeper', 'BEFORE DELETE ON book', 'UPDATE stock SET n = 9'),
    ('run_it', 'BEFORE DELETE ON book', 'UPDATE stock_of_the_owner SET n = 9'), ('run_it', 'BEFORE DELETE ON book', 'SELECT 1 FROM stock FOR UPDATE'),
    ('run_it', 'AFTER DELETE ON book', 'DELETE FROM brand WHERE id = 1'), ('run_it', 'AFTER DELETE ON book', 'TRUNCATE stock, parcel'),
    ('run_it', 'AFTER DELETE ON book', $$SELECT rowbranch.create_branch('more')$$), ('run_it', 'BEFORE DELETE ON book', 'SELECT lock_stock()'),
    ('run_it', 'AFTER DELETE ON book', $$DO 'DECLARE x int; BEGIN x := fail_as_the_owner(); EXCEPTION WHEN division_by_zero THEN NULL; END'; UPDATE stock SET n = 9$$)) v(f, t, c);
CREATE FUNCTION write_as(taken name) RETURNS void LANGUAGE plpgsql AS $$ BEGIN PERFORM set_config('role', taken, true); UPDATE stock SET n = 9 WHERE id = 2; END $$;
SELECT tried('main', $$SELECT write_as('regress_rb_keeper')$$) AS a_role_the_bound_one_takes, tried('main', $$SELECT write_as('agent')$$, true, 'regress_rb_keeper') AS the_bound_one_taken;

\echo == a statement of a key that fails as it starts, and a transaction that is prepared, leave nothing to what comes next
CREATE TRIGGER "A read only" AFTER DELETE ON stand FOR EACH STATEMENT EXECUTE FUNCTION run_it('SET LOCAL transaction_read_only = on');
SET ROLE agent;
DELETE FROM stand WHERE id = 1;
\copy stock FROM /dev/null
RESET ROLE;
DROP TRIGGER "A read only" ON stand;
SET ROLE agent;
BEGIN;
DELETE FROM stand WHERE id = 1;
PREPARE TRANSACTION 'regress_rb_key_action';
BEGIN;
DELETE FROM stand WHERE id = 2 RETURNING id;
ROLLBACK;
ROLLBACK PREPARED 'regress_rb_key_action';
RESET ROLE;

\echo == the same at the end of the transaction, for a trigger that waits until then
CREATE CONSTRAINT TRIGGER set_off AFTER DELETE ON book INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION run_it('UPDATE stock SET n = n + 1 WHERE id = 3');
SET ROLE agent;
BEGIN;
SAVEPOINT s;
DELETE FROM stand WHERE id = 1;
RELEASE s;
COMMIT;
BEGIN;
DELETE FROM maker WHERE id = 2;
SELECT delete_as_the_keeper(2);
SET CONSTRAINTS ALL IMMEDIATE;
SELECT n FROM stock WHERE id = 3;
ROLLBACK;
BEGIN;
DELETE FROM stand WHERE id = 1;
SAVEPOINT s;
ROLLBACK TO s;
COMMIT;
BEGIN;
DELETE FROM stand WHERE id = 1;
SELECT fire_as_the_keeper();
ROLLBACK;
BEGIN;
SAVEPOINT s;
DELETE FROM stand WHERE id = 1;
ROLLBACK TO s;
SELECT delete_as_the_keeper(2);
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
BEGIN;
DELETE FROM stand WHERE id = 1;
SELECT delete_as_the_keeper(2);
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
RESET ROLE;
BEGIN;
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SET LOCAL ROLE regress_rb_keeper;
UPDATE stock SET n = n WHERE id = 3 RETURNING n;
ROLLBACK;
BEGIN;
DROP TRIGGER set_off ON book;
CREATE CONSTRAINT TRIGGER set_off AFTER DELETE ON book INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION run_it('INSERT INTO page VALUES (9, 2)');
CREATE TRIGGER write_too AFTER INSERT ON page FOR EACH ROW EXECUTE FUNCTION run_it('UPDATE stock SET n = n + 1 WHERE id = 3');
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SET LOCAL ROLE regress_rb_keeper;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
CREATE VIEW page_of_the_keeper AS SELECT * FROM page;
ALTER VIEW page_of_the_keeper OWNER TO regress_rb_keeper;
GRANT SELECT, DELETE ON page_of_the_keeper TO agent;
SELECT tried('main', $$DO 'BEGIN WITH gone AS (DELETE FROM page_of_the_keeper WHERE id = 1 RETURNING id) DELETE FROM stand WHERE id = 2; SET CONSTRAINTS ALL IMMEDIATE; END'$$) AS beside_a_write_of_the_owner;
BEGIN;
SELECT rowbranch.unbind_role('agent');
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
RESET ROLE;
SELECT rowbranch.bind_role('agent', 'agent1');
SET CONSTRAINTS ALL IMMEDIATE;
SELECT n FROM stock WHERE id = 3;
ROLLBACK;
BEGIN;
GRANT SELECT, DELETE ON stand TO regress_rb_second;
SET LOCAL rowbranch.branch = 'agent1';
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SAVEPOINT of_one_role;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK TO of_one_role;
SET LOCAL ROLE regress_rb_second;
DELETE FROM stand WHERE id = 2;
RESET ROLE;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;
DROP TRIGGER set_off ON book;
CREATE CONSTRAINT TRIGGER set_off AFTER DELETE ON parcel INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION run_it('SET rowbranch.branch = main; UPDATE stock SET n = n + 1 WHERE id = 3');
SET ROLE agent;
SET rowbranch.branch = 'agent1';
BEGIN;
DELETE FROM stock WHERE id = 2;
COMMIT;
RESET rowbranch.branch;
RESET ROLE;
DROP TRIGGER set_off ON parcel;

\echo == a trigger that runs with the rights of the role is held whoever set it off
CREATE TABLE of_the_role (id integer PRIMARY KEY, stand_id integer REFERENCES stand ON DELETE CASCADE);
INSERT INTO of_the_role VALUES (1, 1);
CREATE VIEW stand_of_the_keeper AS SELECT * FROM stand;
ALTER VIEW stand_of_the_keeper OWNER TO regress_rb_keeper;
GRANT SELECT, DELETE ON stand_of_the_keeper TO agent;
CREATE TRIGGER before_it BEFORE DELETE ON of_the_role FOR EACH ROW WHEN (current_setting('regress.time') = 'before') EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
CREATE TRIGGER after_it AFTER DELETE ON of_the_role FOR EACH ROW WHEN (current_setting('regress.time') = 'after') EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
ALTER TABLE of_the_role OWNER TO agent;
CREATE FUNCTION tried_at(time_of_the_trigger text, session text, statement text, is_bound boolean, writer name) RETURNS text LANGUAGE sql AS $$
    SELECT set_config('regress.time', time_of_the_trigger, true);
    SELECT tried(session, statement, is_bound, writer);
$$;
SELECT time_of_the_trigger, coalesce(writer, 'superuser') AS writer, statement, tried_at(time_of_the_trigger, 'main', statement, false, coalesce(writer, current_user)) AS not_bound,
       tried_at(time_of_the_trigger, 'main', statement, true, coalesce(writer, current_user)) AS on_main, tried_at(time_of_the_trigger, 'other', statement, true, coalesce(writer, current_user)) AS on_other
  FROM unnest(ARRAY['before', 'after']) time_of_the_trigger,
       (VALUES (1, 'regress_rb_keeper', 'DELETE FROM stand WHERE id = 1'), (2, NULL, 'DELETE FROM stand WHERE id = 1'),
               (3, 'agent', 'SELECT delete_as_the_keeper(1)'), (4, 'agent', 'DELETE FROM stand_of_the_keeper WHERE id = 1')) v(nth, writer, statement)
 ORDER BY time_of_the_trigger DESC, nth;

\echo == a role that is not bound is not held for its own trigger, also when it deletes through a view of the bound one, nor for a bound one between its delete and the enabled table
CREATE VIEW stand_of_the_role AS SELECT * FROM stand;
ALTER VIEW stand_of_the_role OWNER TO agent;
GRANT SELECT, DELETE ON stand_of_the_role TO regress_rb_keeper;
CREATE TRIGGER before_it BEFORE DELETE ON book FOR EACH ROW WHEN (current_setting('regress.time') = 'before') EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
CREATE TRIGGER after_it AFTER DELETE ON book FOR EACH ROW WHEN (current_setting('regress.time') = 'after') EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
CREATE CONSTRAINT TRIGGER at_the_end AFTER DELETE ON book INITIALLY DEFERRED FOR EACH ROW WHEN (current_setting('regress.time') = 'late') EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
SELECT time_of_the_trigger, tried_at(time_of_the_trigger, 'main', $$DO 'BEGIN DELETE FROM stand_of_the_role WHERE id = 2; SET CONSTRAINTS ALL IMMEDIATE; END'$$, true, 'regress_rb_keeper') AS as_the_keeper
  FROM unnest(ARRAY['late', 'before', 'after']) time_of_the_trigger;
ALTER TABLE line OWNER TO agent;
SELECT tried('main', 'DELETE FROM maker WHERE id = 1', true, current_user) AS as_a_superuser, tried('main', 'DELETE FROM maker WHERE id = 1') AS as_the_role;
ALTER TABLE line OWNER TO CURRENT_USER;

\echo == what fires in the same transaction after a key action: triggers of the role are held, and those of the owner of the table are not where COPY, TRUNCATE or INSERT fires them
CREATE TABLE jotted (id integer);
CREATE TABLE filed (id integer);
CREATE CONSTRAINT TRIGGER write_late AFTER INSERT ON jotted INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
CREATE TRIGGER write_now AFTER INSERT OR TRUNCATE ON filed FOR EACH STATEMENT EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
CREATE TABLE filed_by_the_keeper (id integer);
CREATE TRIGGER write_now AFTER INSERT OR TRUNCATE ON filed_by_the_keeper FOR EACH STATEMENT EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
ALTER TABLE jotted OWNER TO agent;
ALTER TABLE filed OWNER TO agent;
ALTER TABLE filed_by_the_keeper OWNER TO regress_rb_keeper;
GRANT pg_read_server_files TO agent, regress_rb_keeper;
SELECT set_config('regress.time', 'never', false);
SELECT statement, tried('main', format('DO %L', format('BEGIN DELETE FROM stand_of_the_keeper WHERE id = 1; %s; SET CONSTRAINTS ALL IMMEDIATE; END', statement))) AS on_main,
       tried('other', format('DO %L', format('BEGIN DELETE FROM stand_of_the_keeper WHERE id = 1; %s; SET CONSTRAINTS ALL IMMEDIATE; END', statement))) AS on_other
  FROM unnest(ARRAY['INSERT INTO jotted VALUES (1)', $$COPY filed FROM '/dev/null'$$, 'TRUNCATE filed']) statement;
BEGIN;
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SET LOCAL ROLE regress_rb_keeper;
INSERT INTO filed_by_the_keeper VALUES (1);
COPY filed_by_the_keeper FROM '/dev/null';
TRUNCATE filed_by_the_keeper;
SELECT DISTINCT n FROM stock;
ROLLBACK;

\echo == a rule of a table that a key action writes: asked as its owner and as the role of the statement, whether or not it finds a row. A rule of the role under a delete by another, one of another under a delete by the role, and one under a delete by its owner
GRANT SELECT, INSERT, DELETE ON notes TO regress_rb_keeper;
CREATE FUNCTION ruled(action text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    of_the_role text;
    of_the_keeper text;
BEGIN
    EXECUTE 'CREATE RULE set_off AS ON DELETE TO of_the_role DO ' || action;
    of_the_role := tried('main', 'DELETE FROM stand WHERE id = 1', true, 'regress_rb_keeper');
    DROP RULE set_off ON of_the_role;
    EXECUTE 'CREATE RULE set_off AS ON DELETE TO book DO ' || action;
    of_the_keeper := concat_ws(' / ', tried('main', 'DELETE FROM stand WHERE id = 1'), tried('main', 'DELETE FROM stand WHERE id = 1', true, 'regress_rb_keeper'));
    DROP RULE set_off ON book;
    RETURN of_the_role || ' / ' || of_the_keeper;
END
$$;
SELECT action, ruled(action) FROM unnest(ARRAY[
    'UPDATE stock SET n = 9', 'UPDATE stock SET n = 9 WHERE id = 99', 'WITH written AS (UPDATE stock SET n = 9 RETURNING id) SELECT * FROM written',
    'SELECT id FROM stock FOR UPDATE', 'UPDATE stock_of_the_owner SET n = 9', 'DELETE FROM brand WHERE id = 1',
    'WITH gone AS (DELETE FROM brand WHERE id = 1 RETURNING id) SELECT * FROM gone', 'INSERT INTO notes VALUES (old.id)']) action;
SELECT action, tried('main', 'CREATE TEMP TABLE own_stand (id integer PRIMARY KEY); CREATE TEMP TABLE own_book (stand_id integer REFERENCES own_stand ON DELETE CASCADE);
    INSERT INTO own_stand VALUES (1); INSERT INTO own_book VALUES (1); CREATE RULE set_off AS ON DELETE TO own_book DO ' || action || '; DELETE FROM own_stand') AS in_temporary_tables_of_the_role
  FROM unnest(ARRAY['WITH written AS (UPDATE stock SET n = 9 RETURNING id) SELECT * FROM written', 'SELECT id FROM stock FOR UPDATE']) action;
GRANT DELETE ON rowbranch.role_bindings TO agent;
CREATE RULE set_off AS ON DELETE TO of_the_role DO DELETE FROM rowbranch.role_bindings;
SELECT tried('main', 'DELETE FROM stand WHERE id = 1', true, 'regress_rb_keeper') AS the_list;
DROP RULE set_off ON of_the_role;
REVOKE DELETE ON rowbranch.role_bindings FROM agent;
BEGIN;
CREATE TABLE signed (id integer PRIMARY KEY, stand_id integer REFERENCES stand ON DELETE CASCADE);
SELECT rowbranch.enable('signed');
CREATE RULE set_off AS ON DELETE TO of_the_role DO INSERT INTO notes VALUES (old.id);
SET LOCAL ROLE regress_rb_keeper;
DELETE FROM stand WHERE id = 1 RETURNING id AS beside_a_rule_that_writes_no_parent;
ROLLBACK;
BEGIN;
CREATE TABLE crate (id integer PRIMARY KEY);
CREATE TABLE tag_on_a_crate (crate_id integer REFERENCES crate ON DELETE CASCADE);
INSERT INTO crate VALUES (1);
INSERT INTO tag_on_a_crate VALUES (1);
ALTER TABLE tag_on_a_crate OWNER TO regress_rb_keeper;
GRANT SELECT, DELETE ON crate TO agent;
CREATE TRIGGER set_off AFTER DELETE ON tag_on_a_crate FOR EACH ROW EXECUTE FUNCTION run_it('UPDATE stock SET n = 9');
SELECT tried('main', 'DELETE FROM stand WHERE id = 1', true, current_user) AS before_the_rule_deletes_a_parent;
CREATE RULE set_off AS ON DELETE TO of_the_role DO DELETE FROM crate WHERE id = 1;
SELECT tried('main', 'DELETE FROM stand WHERE id = 1', true, current_user) AS the_next_action_fires_a_trigger_of_another;
DROP TRIGGER set_off ON tag_on_a_crate;
CREATE RULE set_off AS ON DELETE TO tag_on_a_crate DO UPDATE stock SET n = 9;
SELECT tried('main', 'DELETE FROM stand WHERE id = 1', true, current_user) AS the_next_action_runs_a_rule_of_another;
ROLLBACK;
BEGIN;
GRANT INSERT ON jotted TO regress_rb_keeper;
CREATE RULE set_off AS ON DELETE TO book DO INSTEAD (INSERT INTO jotted VALUES (1); DELETE FROM notes WHERE id = old.id);
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SET CONSTRAINTS ALL IMMEDIATE;
ROLLBACK;

\echo == a function that writes with COPY as the statement of a rule starts, after it was called to plan that
CREATE TABLE drawer (id integer) PARTITION BY LIST (id);
CREATE TABLE drawer_1 PARTITION OF drawer FOR VALUES IN (1);
CREATE TABLE drawer_2 PARTITION OF drawer FOR VALUES IN (2);
CREATE FUNCTION copy_if_it_can() RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
    COPY stock FROM '/dev/null';
    PERFORM set_config('regress.copied', 'yes', true);
    RETURN 1;
EXCEPTION WHEN insufficient_privilege THEN
    RETURN 1;
END
$$;
CREATE FUNCTION number_of_a_drawer() RETURNS integer LANGUAGE plpgsql STABLE AS $$ BEGIN RETURN copy_if_it_can(); END $$;
GRANT INSERT ON stock TO regress_rb_keeper;
GRANT SELECT ON drawer TO regress_rb_keeper;
CREATE RULE set_off AS ON DELETE TO book DO SELECT * FROM drawer WHERE id = number_of_a_drawer();
BEGIN;
SET LOCAL regress.copied = 'no';
SET LOCAL ROLE agent;
DELETE FROM stand WHERE id = 1;
SHOW regress.copied;
ROLLBACK;
DROP RULE set_off ON book;
REVOKE pg_read_server_files FROM agent, regress_rb_keeper;

\echo == a materialized view that is refreshed is read as its owner, also from a function of the role
CREATE FUNCTION write_and_count() RETURNS bigint LANGUAGE sql AS $$ UPDATE public.stock SET n = 9 WHERE id = 2; SELECT count(*) FROM public.stock $$;
CREATE MATERIALIZED VIEW counted AS SELECT write_and_count() AS n WITH NO DATA;
ALTER MATERIALIZED VIEW counted OWNER TO regress_rb_keeper;
GRANT MAINTAIN ON counted TO agent;
CREATE FUNCTION refresh_counted() RETURNS void LANGUAGE sql AS $$ REFRESH MATERIALIZED VIEW counted $$;
SELECT tried('main', 'SELECT refresh_counted()') AS in_a_function, tried('main', 'REFRESH MATERIALIZED VIEW counted') AS alone;
ALTER MATERIALIZED VIEW counted OWNER TO CURRENT_USER;
GRANT MAINTAIN ON counted TO regress_rb_keeper;
SELECT set_off('run_it', 'AFTER DELETE ON book', 'REFRESH MATERIALIZED VIEW counted') AS in_a_trigger;

\echo == nothing of all this was kept
SELECT rows_elsewhere() = rows AS is_as_it_was FROM at_first;
SELECT rows_of('agent1');

\echo == the owner of the tables is bound: its own writes are held, and not the keys that others write
CREATE FUNCTION write_for_a_row_of_the_branch(id integer) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF id = 6 THEN
        PERFORM set_config('rowbranch.branch', 'main', true);
        UPDATE public.stock SET n = 9;
    END IF;
    RETURN true;
END
$$;
CREATE ROLE regress_rb_owner;
CREATE ROLE regress_rb_clerk LOGIN;
ALTER TABLE stock OWNER TO regress_rb_owner;
ALTER TABLE parcel OWNER TO regress_rb_owner;
GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON stock, parcel TO regress_rb_clerk;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_clerk;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text) TO regress_rb_clerk;
SELECT rowbranch.bind_role('regress_rb_owner', 'agent1');
SET ROLE regress_rb_owner;
UPDATE stock SET n = 9 WHERE id = 1;
SET rowbranch.branch = 'agent1';
INSERT INTO stock VALUES (6, 6);
INSERT INTO parcel VALUES (6, 6);
RESET rowbranch.branch;
BEGIN;
ALTER TABLE parcel ADD CONSTRAINT looked CHECK (write_for_a_row_of_the_branch(stock_id));
ROLLBACK;
CREATE TRIGGER write_on_main BEFORE DELETE ON parcel FOR EACH ROW WHEN (old.id = 2) EXECUTE FUNCTION run_it('SET LOCAL rowbranch.branch = main; UPDATE stock SET n = 9');
SET ROLE regress_rb_clerk;
INSERT INTO parcel VALUES (3, 3);
DELETE FROM stock WHERE id = 1;
SET rowbranch.branch = 'other';
INSERT INTO parcel VALUES (4, 3);
DELETE FROM stock WHERE id = 2;
RESET ROLE;
DROP TRIGGER write_on_main ON parcel;
SET ROLE regress_rb_clerk;
DELETE FROM stock WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.merge('other');
SET rowbranch.branch = 'untouched';
TRUNCATE stock, parcel;
SELECT count(*) FROM stock;
RESET rowbranch.branch;
BEGIN;
TRUNCATE stock, parcel;
ROLLBACK;
RESET ROLE;
BEGIN;
CREATE TABLE label (id integer PRIMARY KEY, stock_id integer REFERENCES stock);
GRANT INSERT ON label TO agent;
SET LOCAL ROLE agent;
INSERT INTO label VALUES (1, 3);
ROLLBACK;
CREATE TABLE rack (id integer PRIMARY KEY);
CREATE TABLE racked (id integer PRIMARY KEY, rack_id integer REFERENCES rack ON DELETE CASCADE);
INSERT INTO rack VALUES (1);
INSERT INTO racked VALUES (1, 1);
ALTER TABLE racked OWNER TO regress_rb_owner;
CREATE FUNCTION write_as_the_one_of_the_key() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE stock SET n = 9; RETURN OLD; END $$;
CREATE TRIGGER write_elsewhere BEFORE DELETE ON racked FOR EACH ROW EXECUTE FUNCTION write_as_the_one_of_the_key();
BEGIN;
DELETE FROM rack;
ROLLBACK;

\echo == the binding stays with the role and with the name of the branch
SELECT rowbranch.drop_branch('agent1');
\c - agent
UPDATE stock SET n = 9 WHERE id = 3;
SET rowbranch.branch = 'main';
UPDATE stock SET n = 9 WHERE id = 3;
\c - :admin
ALTER ROLE agent RENAME TO regress_rb_renamed;
SELECT rowbranch.create_branch('agent1');
SET ROLE regress_rb_renamed;
UPDATE stock SET n = 9 WHERE id = 3;
SET rowbranch.branch = 'agent1';
UPDATE stock SET n = 9 WHERE id = 3 RETURNING n;
RESET rowbranch.branch;
RESET ROLE;
ALTER ROLE regress_rb_renamed RENAME TO agent;

\echo == bound again, unbound, and bound to main in a replica session
SELECT rowbranch.bind_role('agent', 'other');
SELECT * FROM rowbranch.bound_roles();
SELECT rowbranch.unbind_role('agent');
SET ROLE agent;
UPDATE stock SET n = 9 WHERE id = 3 RETURNING n;
RESET ROLE;
SET session_replication_role = replica;
SELECT rowbranch.bind_role('agent', 'main');
RESET session_replication_role;
SET ROLE agent;
UPDATE stock SET n = 10 WHERE id = 3 RETURNING n;
SET rowbranch.branch = 'agent1';
UPDATE stock SET n = 10 WHERE id = 3 RETURNING n;
SET regress.next_branch = 'main';
INSERT INTO two_of_the_role VALUES (9, 9);
RESET rowbranch.branch;
BEGIN;
SELECT rowbranch.merge_from('other');
ROLLBACK;
RESET ROLE;

\echo == a transaction that is open when another session binds the role
\setenv PGDATABASE :DBNAME
SELECT rowbranch.unbind_role('agent'), rowbranch.create_branch('unchanged');
\c - agent
SET rowbranch.branch = 'main';
SET plan_cache_mode = force_generic_plan;
PREPARE raise_n AS UPDATE stock SET n = n + 1 WHERE id = 3 RETURNING n;
BEGIN;
EXECUTE raise_n;
EXECUTE raise_n;
\! psql -X -q -At -c "SELECT rowbranch.bind_role('agent', 'agent1')"
EXECUTE raise_n;
ROLLBACK;
\! psql -X -q -At -c "SELECT rowbranch.unbind_role('agent')"
BEGIN;
TRUNCATE stock, parcel;
TRUNCATE stock, parcel;
\! psql -X -q -At -c "SELECT rowbranch.bind_role('agent', 'agent1')"
TRUNCATE stock, parcel;
ROLLBACK;
\! psql -X -q -At -c "SELECT rowbranch.unbind_role('agent')"
BEGIN;
SELECT rowbranch.merge('unchanged');
\! psql -X -q -At -c "SELECT rowbranch.bind_role('agent', 'agent1')"
SELECT rowbranch.merge('unchanged');
ROLLBACK;
\! psql -X -q -At -c "SELECT rowbranch.unbind_role('agent')"
\c - :admin
SELECT rowbranch.bind_role('agent', 'agent1');

\echo == what cannot be bound, and who can bind
CREATE ROLE regress_rb_super SUPERUSER;
SELECT rowbranch.bind_role('regress_rb_super', 'agent1');
SELECT rowbranch.bind_role('agent', 'nosuch');
SELECT rowbranch.bind_role('agent', 'kept');
SELECT rowbranch.bind_role('agent', NULL);
SELECT rowbranch.bind_role(NULL, 'agent1');
SELECT rowbranch.unbind_role('regress_rb_super');
SELECT rowbranch.unbind_role_by_name('agent');
SET ROLE regress_rb_clerk;
SELECT rowbranch.bind_role('agent', 'agent1');
SELECT rowbranch.unbind_role('agent');
SELECT rowbranch.unbind_role_by_name('agent');
RESET ROLE;
ALTER ROLE regress_rb_owner SUPERUSER;
SET ROLE regress_rb_owner;
UPDATE stock SET n = 11 WHERE id = 3 RETURNING n;
RESET ROLE;

\echo == a role that is dropped and made again
CREATE FUNCTION writes_on(writer name) RETURNS text LANGUAGE sql AS $$
    SELECT string_agg(branch, ' ' ORDER BY branch) FROM unnest(ARRAY['main', 'agent1', 'other']) branch WHERE tried(branch, 'UPDATE stock SET n = n', true, writer) NOT LIKE '42501%'
$$;
GRANT SELECT, UPDATE ON stock TO PUBLIC;
CREATE ROLE regress_rb_first;
SELECT rowbranch.bind_role('regress_rb_first', 'agent1');
SELECT writes_on('regress_rb_first');
DROP ROLE regress_rb_first;
SELECT * FROM rowbranch.bound_roles() WHERE role LIKE '%first';
CREATE ROLE regress_rb_first;
SELECT writes_on('regress_rb_first');
SELECT rowbranch.unbind_role('regress_rb_first');

\echo == one that is dropped under another name than it was bound under: the binding goes back to that one
SELECT rowbranch.bind_role('regress_rb_first', 'agent1');
ALTER ROLE regress_rb_first RENAME TO regress_rb_later;
DROP ROLE regress_rb_later;
CREATE ROLE regress_rb_first;
CREATE ROLE regress_rb_later;
SELECT writes_on('regress_rb_first') AS first, writes_on('regress_rb_later') AS later;
DROP ROLE regress_rb_later;

\echo == and passes to another role of that name, which nobody bound, until it is taken back
SELECT rowbranch.bind_role('regress_rb_first', 'agent1');
ALTER ROLE regress_rb_first RENAME TO regress_rb_later;
CREATE ROLE regress_rb_first;
SELECT writes_on('regress_rb_first') AS first, writes_on('regress_rb_later') AS later;
DROP ROLE regress_rb_later;
SELECT writes_on('regress_rb_first');
SELECT * FROM rowbranch.bound_roles() WHERE role LIKE '%first';
\set VERBOSITY default
SET ROLE regress_rb_first;
UPDATE stock SET n = n;
RESET ROLE;
\set VERBOSITY terse
SELECT rowbranch.unbind_role_by_name('regress_rb_first');
SELECT writes_on('regress_rb_first');

\echo == but not when that one was bound itself, which writes down the names of now
SELECT rowbranch.bind_role('regress_rb_first', 'agent1');
ALTER ROLE regress_rb_first RENAME TO regress_rb_later;
CREATE ROLE regress_rb_first;
SELECT rowbranch.bind_role('regress_rb_first', 'other');
DROP ROLE regress_rb_later;
SELECT writes_on('regress_rb_first');
SELECT rowbranch.bind_role('regress_rb_first', 'agent1');
SELECT * FROM rowbranch.bound_roles() WHERE role LIKE '%first' OR role LIKE '%later';
SELECT rowbranch.unbind_role_by_name('regress_rb_later');

\echo == a bound role that is given the name of another bound one, which is dropped, is held by both bindings
CREATE ROLE regress_rb_later;
SELECT rowbranch.bind_role('regress_rb_later', 'other');
ALTER ROLE regress_rb_first RENAME TO regress_rb_gone;
ALTER ROLE regress_rb_later RENAME TO regress_rb_first;
SELECT writes_on('regress_rb_first');
DROP ROLE regress_rb_gone;
GRANT regress_rb_first TO regress_rb_mate;
\set VERBOSITY default
SET ROLE regress_rb_first;
UPDATE stock SET n = n;
RESET ROLE;
GRANT regress_rb_second TO regress_rb_first;
SET ROLE regress_rb_first;
UPDATE stock SET n = n;
SET ROLE regress_rb_mate;
SELECT rowbranch.merge('agent1');
RESET ROLE;
\set VERBOSITY terse
SELECT rowbranch.bind_role('regress_rb_first', 'other');
REVOKE regress_rb_second FROM regress_rb_first;
SELECT writes_on('regress_rb_first');
SELECT rowbranch.unbind_role('regress_rb_first');
DROP ROLE regress_rb_first;

SELECT rowbranch.drop_branch('agent1'), rowbranch.drop_branch('other'), rowbranch.drop_branch('untouched'), rowbranch.drop_branch('unchanged'), rowbranch.drop_tag('kept');
DROP VIEW wares_of_the_role, stock_of_the_role, two_of_the_role, stock_of_the_owner, brand_of_the_owner, page_of_the_keeper, stand_of_the_keeper, stand_of_the_role;
DROP MATERIALIZED VIEW counted;
DROP TABLE accounts, at_first, jotted, filed, filed_by_the_keeper, of_the_role, page, tally, book, stand, ways, notes, ruled, goods, plant_abroad, plant, line, maker, kind, brand, parcel, stock, wares_on_hand, wares, racked, rack, drawer;
DROP FUNCTION writes_on, rows_of, rows_elsewhere, tried, to_own, to_own_by_set, to_own_by_execute, to_own_by_the_view, to_own_and_read, to_branch, write_after_leaving, to_own_in_a_trigger,
    write_as_the_owner, write_as_the_one_of_the_key, look, set_off, run_it, run_it_in_a_schema, run_it_as_the_keeper, delete_as_the_keeper, fire_as_the_keeper, lock_stock, fail_as_the_owner, ruled, copy_if_it_can, number_of_a_drawer, tried_at, write_as, write_and_count, refresh_counted, write_for_a_row_of_the_branch;

\echo == a role that is dropped stays listed, and is carried by pg_dump, which any role can run
DROP ROLE regress_rb_second;
SELECT * FROM rowbranch.bound_roles();
\! pg_dump -U regress_rb_clerk -N public -N rowbranch_storage -a | sed -n '/^COPY rowbranch.role_bindings/,/^\\\.$/p'

\echo == a session that wrote before the extension was there
CREATE DATABASE regress_rb_late;
\c regress_rb_late
CREATE TABLE stock (id integer PRIMARY KEY, n integer);
GRANT ALL ON stock TO agent;
CREATE SCHEMA rowbranch CREATE TABLE role_bindings (a integer, b integer);
INSERT INTO rowbranch.role_bindings VALUES (1, 1);
\c regress_rb_late
SET ROLE agent;
INSERT INTO stock VALUES (1, 1);
RESET ROLE;
DROP SCHEMA rowbranch CASCADE;
\c regress_rb_late
SET ROLE agent;
INSERT INTO stock VALUES (2, 2);
RESET ROLE;
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('stock'), rowbranch.create_branch('agent1');
SET ROLE agent;
UPDATE stock SET n = 2 RETURNING n;
RESET ROLE;
BEGIN;
SELECT rowbranch.bind_role('agent', 'agent1');
\! psql -X -q -At -d regress_rb_late -v VERBOSITY=terse -c "SET lock_timeout = '100ms'" -c "SELECT rowbranch.bind_role('agent', 'main')"
COMMIT;
SET ROLE agent;
UPDATE stock SET n = 3 RETURNING n;
RESET ROLE;
\getenv first_database PGDATABASE
\c :first_database
DROP DATABASE regress_rb_late;

\echo == a restore where a bound role is missing: the others are bound, and it is once it is made
SELECT '/tmp/rowbranch_own_branch_' || pg_backend_pid() AS scratch \gset
\setenv ROWBRANCH_SCRATCH :scratch
CREATE ROLE regress_rb_there;
CREATE ROLE regress_rb_missing;
CREATE ROLE "regress_rb Odd";
CREATE ROLE regress_rb_former;
CREATE DATABASE regress_rb_dumped;
\c regress_rb_dumped
CREATE EXTENSION pg_rowbranch;
CREATE TABLE stock (id integer PRIMARY KEY, n integer);
INSERT INTO stock VALUES (1, 1);
GRANT SELECT, UPDATE ON stock TO PUBLIC;
SELECT rowbranch.create_branch('b'), rowbranch.bind_role('regress_rb_there', 'b'), rowbranch.bind_role('regress_rb_missing', 'b'), rowbranch.bind_role('"regress_rb Odd"', 'b'), rowbranch.bind_role('regress_rb_former', 'b');
\c :first_database
ALTER ROLE regress_rb_former RENAME TO regress_rb_of_now;
\! pg_dump -N rowbranch_storage -f "$ROWBRANCH_SCRATCH" regress_rb_dumped
DROP ROLE regress_rb_missing, "regress_rb Odd";
CREATE DATABASE regress_rb_restored;
\! psql -X -q -v ON_ERROR_STOP=1 -d regress_rb_restored -f "$ROWBRANCH_SCRATCH" > /dev/null; rm "$ROWBRANCH_SCRATCH"
ALTER ROLE regress_rb_there RENAME TO regress_rb_renamed;
\c regress_rb_restored
SELECT * FROM rowbranch.bound_roles();
\! pg_dump -N public -N rowbranch_storage -a regress_rb_restored | sed -n '/^COPY rowbranch.role_bindings/,/^\\\.$/p'
ALTER ROLE regress_rb_renamed RENAME TO "regress_rb Odd";
SELECT rowbranch.unbind_role_by_name('regress_rb Odd');
SELECT * FROM rowbranch.bound_roles();
ALTER ROLE "regress_rb Odd" RENAME TO regress_rb_renamed;
SELECT rowbranch.enable('stock'), rowbranch.create_branch('b');
SET ROLE regress_rb_renamed;
UPDATE stock SET n = 2 RETURNING n;
SET ROLE regress_rb_of_now;
UPDATE stock SET n = 3 RETURNING n;
RESET ROLE;
CREATE ROLE regress_rb_missing;
SET ROLE regress_rb_missing;
UPDATE stock SET n = 4 RETURNING n;
RESET ROLE;
SELECT * FROM rowbranch.bound_roles();
SELECT rowbranch.bind_role('regress_rb_missing', 'b');
SELECT * FROM rowbranch.bound_roles();
CREATE PUBLICATION everything FOR ALL TABLES;
SELECT rowbranch.unbind_role('regress_rb_missing');
SET ROLE regress_rb_missing;
UPDATE stock SET n = 5 RETURNING n;
RESET ROLE;
\c :first_database
DROP DATABASE regress_rb_restored;
DROP DATABASE regress_rb_dumped;
DROP ROLE regress_rb_renamed, regress_rb_of_now, regress_rb_missing;

DROP OWNED BY agent, regress_rb_clerk, regress_rb_pool, regress_rb_keeper;
DROP ROLE agent, regress_rb_keeper, regress_rb_pool, regress_rb_mate, regress_rb_owner, regress_rb_clerk, regress_rb_super;
DELETE FROM rowbranch.role_bindings;
