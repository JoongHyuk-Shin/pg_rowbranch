\set VERBOSITY terse
SET client_min_messages = warning;
CREATE EXTENSION IF NOT EXISTS pg_rowbranch;
RESET client_min_messages;
CREATE TABLE item (id integer PRIMARY KEY, qty integer NOT NULL, note text);
CREATE INDEX item_qty ON item (qty);
INSERT INTO item VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');
CREATE TABLE tag (item_id integer, label text);
INSERT INTO tag VALUES (1, 'x'), (3, 'y'), (5, 'z');
CREATE TABLE part (item_id integer REFERENCES item, name text);
SELECT rowbranch.enable('item');
CREATE VIEW item_view AS SELECT id, qty FROM item WHERE qty >= 20;
CREATE FUNCTION item_total() RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
    RETURN (SELECT sum(qty) FROM item);
END
$$;
CREATE FUNCTION items_over(integer) RETURNS SETOF item LANGUAGE sql STABLE AS $$ SELECT * FROM item WHERE qty > $1 $$;
SELECT rowbranch.create_branch('feature');
SELECT layer AS item_layer FROM rowbranch.enabled WHERE relid = 'item'::regclass \gset

UPDATE item SET qty = 11 WHERE id = 1;
DELETE FROM item WHERE id = 2;
INSERT INTO item VALUES (4, 40, 'd');
SET rowbranch.branch = 'feature';
UPDATE item SET qty = 33, note = 'c on feature' WHERE id = 3;
INSERT INTO item VALUES (5, 50, 'e');
DELETE FROM item WHERE id = 1;
RESET rowbranch.branch;

SELECT * FROM item ORDER BY id;
SET rowbranch.branch = 'feature';
SELECT * FROM item ORDER BY id;
SELECT qty FROM item WHERE id = 2;
SELECT count(*), sum(qty) FROM item;
SELECT id FROM item WHERE qty = 33;
SELECT * FROM item_view ORDER BY id;
SELECT i.id, t.label FROM item i JOIN tag t ON t.item_id = i.id ORDER BY i.id;
WITH big AS (SELECT * FROM item WHERE qty > 25) SELECT id FROM big ORDER BY id;
SELECT label FROM tag t WHERE NOT EXISTS (SELECT 1 FROM item i WHERE i.id = t.item_id);
SELECT item_total();
SELECT id FROM items_over(25) ORDER BY id;
SELECT i FROM item i WHERE id = 5;
PREPARE by_id(integer) AS SELECT qty FROM item WHERE id = $1;
SET plan_cache_mode = force_generic_plan;
EXECUTE by_id(3);
RESET rowbranch.branch;
EXECUTE by_id(3);
SET rowbranch.branch = 'feature';
EXECUTE by_id(3);
SELECT tableoid FROM item;
MERGE INTO item USING tag ON item.id = tag.item_id WHEN MATCHED THEN UPDATE SET id = 0;
SELECT qty FROM item WHERE id = 3 FOR UPDATE;
SELECT qty FROM item_view WHERE id = 3 FOR KEY SHARE;
SELECT i.id, t.label FROM item i JOIN tag t ON t.item_id = i.id ORDER BY i.id FOR UPDATE OF t;
SELECT count(*) FROM item TABLESAMPLE BERNOULLI (50);
INSERT INTO part VALUES (5, 'item 5 is a row of feature alone');
INSERT INTO part VALUES (2, 'item 2 is gone from main and feature still reads it');
INSERT INTO part VALUES (1, 'item 1 is a row of main that feature deleted');
SELECT item_id FROM part;
DELETE FROM part;
SET rowbranch.branch = 'nope';
SELECT * FROM item;
RESET rowbranch.branch;

SELECT rowbranch.create_branch('later');
SET rowbranch.branch = 'later';
SELECT * FROM item ORDER BY id;
SET rowbranch.branch = 'main';
SELECT * FROM item ORDER BY id;
RESET rowbranch.branch;

INSERT INTO item VALUES (6, 60, 'f'), (7, 70, 'g');
SELECT rowbranch.create_branch('work');
UPDATE item SET qty = 41 WHERE id = 4;
CREATE SEQUENCE item_once;
SET rowbranch.branch = 'work';
\set QUIET off
INSERT INTO item VALUES (1, 0, 'dup');
UPDATE item SET qty = qty + 1 WHERE id = 4 RETURNING id, qty;
SELECT count(*) FROM :item_layer WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = 'work');
UPDATE item SET qty = qty + 1 WHERE id = 4 RETURNING id, qty;
UPDATE item SET qty = item.qty + 1 FROM (VALUES (1), (1), (3)) AS given(id) WHERE given.id = item.id;
SELECT count(*) FROM :item_layer WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = 'work');
UPDATE item SET note = upper(note) WHERE qty < 35;
WITH big AS (SELECT id FROM item WHERE qty > 60) UPDATE item SET note = 'big' WHERE id IN (SELECT id FROM big);
SELECT count(*) FROM :item_layer WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = 'work');
UPDATE item SET qty = qty + 1 WHERE id = 6 AND nextval('item_once') = 1;
SELECT count(*) FROM :item_layer WHERE rb_layer = (SELECT layer FROM rowbranch.branch_list WHERE name = 'work');
DELETE FROM item WHERE id = 3 RETURNING id, qty, note;
DELETE FROM item WHERE id = 1 RETURNING id, qty, note;
INSERT INTO item VALUES (3, 300, 'again') RETURNING *;
INSERT INTO item VALUES (4, 0, 'dup');
INSERT INTO item VALUES (8, 80, 'h'), (9, 90, 'i');
UPDATE item_view SET qty = qty + 1 WHERE id = 7;
PREPARE bump(integer) AS UPDATE item SET qty = qty + 1 WHERE id = $1 RETURNING qty;
EXECUTE bump(8);
EXECUTE bump(8);
DO $$
DECLARE
    deleted bigint;
BEGIN
    DELETE FROM item WHERE id >= 9;
    GET DIAGNOSTICS deleted = ROW_COUNT;
    RAISE NOTICE 'deleted % of work', deleted;
END
$$;
\set QUIET on
SELECT * FROM item ORDER BY id;
DEALLOCATE bump;
RESET rowbranch.branch;
SELECT * FROM item ORDER BY id;
SELECT name, parent FROM rowbranch.branches() ORDER BY name;
SELECT rowbranch.drop_branch('work');
DELETE FROM item WHERE id IN (6, 7);
UPDATE item SET qty = 40 WHERE id = 4;

BEGIN;
SELECT rowbranch.create_branch('undone');
SET LOCAL rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 1;
ROLLBACK;
UPDATE item SET qty = 12 WHERE id = 1;
SELECT rowbranch.create_branch('undone');
SET rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('undone');
UPDATE item SET qty = 11 WHERE id = 1;

BEGIN;
SAVEPOINT before_branch;
SELECT rowbranch.create_branch('undone');
SET LOCAL rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 1;
ROLLBACK TO before_branch;
UPDATE item SET qty = 12 WHERE id = 1;
SELECT rowbranch.create_branch('undone');
SET LOCAL rowbranch.branch = 'undone';
SELECT qty FROM item WHERE id = 1;
ROLLBACK;

SET rowbranch.branch = 'ghost';
PREPARE ghost_read AS SELECT qty FROM item WHERE id = 1;
BEGIN;
SELECT rowbranch.create_branch('ghost');
EXECUTE ghost_read;
ROLLBACK;
EXECUTE ghost_read;
BEGIN;
SAVEPOINT before_ghost;
SELECT rowbranch.create_branch('ghost');
EXECUTE ghost_read;
ROLLBACK TO before_ghost;
EXECUTE ghost_read;
ROLLBACK;
BEGIN;
SELECT rowbranch.create_branch('ghost');
EXECUTE ghost_read;
SELECT qty FROM item WHERE id = 1;
PREPARE TRANSACTION 'rb_ghost';
EXECUTE ghost_read;
SELECT qty FROM item WHERE id = 1;
ROLLBACK PREPARED 'rb_ghost';
DEALLOCATE ghost_read;
RESET rowbranch.branch;

\setenv PGDATABASE :DBNAME
SELECT rowbranch.create_branch('again');
SET rowbranch.branch = 'again';
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT qty FROM item WHERE id = 1;
\! psql -X -q -At -c "SELECT rowbranch.drop_branch('again')" -c "UPDATE item SET qty = qty + 100 WHERE id = 1" -c "SELECT rowbranch.create_branch('again')" -c "SELECT 'another session dropped the branch, changed main and made the branch again'"
SELECT qty FROM item WHERE id = 1;
ROLLBACK;
SELECT qty FROM item WHERE id = 1;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT qty FROM item WHERE id = 1;
\! psql -X -q -At -c "SELECT rowbranch.drop_branch('again')" -c "SELECT 'another session dropped the branch'"
SELECT qty FROM item WHERE id = 1;
ROLLBACK;
SELECT qty FROM item WHERE id = 1;
RESET rowbranch.branch;
UPDATE item SET qty = qty - 100 WHERE id = 1;

CREATE ROLE regress_rb_reader;
GRANT SELECT ON item TO regress_rb_reader;
ALTER TABLE item ENABLE ROW LEVEL SECURITY;
CREATE POLICY one_row ON item FOR SELECT TO regress_rb_reader USING (id = 1);
SELECT rowbranch.create_branch('guarded');
UPDATE item SET qty = 31 WHERE id = 3;
SET rowbranch.branch = 'guarded';
SET ROLE regress_rb_reader;
SELECT id, qty FROM item ORDER BY id;
RESET ROLE;
SELECT id, qty FROM item ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('guarded');
UPDATE item SET qty = 30 WHERE id = 3;
DROP POLICY one_row ON item;
ALTER TABLE item DISABLE ROW LEVEL SECURITY;
DROP OWNED BY regress_rb_reader;
DROP ROLE regress_rb_reader;

CREATE TABLE secret (id integer PRIMARY KEY, owner text NOT NULL, note text);
INSERT INTO secret VALUES (1, 'alice', 'a1'), (2, 'bob', 'b2'), (3, 'alice', 'a3'), (4, 'alice', 'a4');
SELECT rowbranch.enable('secret');
CREATE ROLE regress_rb_bob;
GRANT SELECT, INSERT, UPDATE, DELETE ON secret TO regress_rb_bob;
ALTER TABLE secret ENABLE ROW LEVEL SECURITY;
CREATE POLICY own_rows ON secret TO regress_rb_bob USING (owner = 'bob') WITH CHECK (owner = 'bob');
CREATE FUNCTION told(text) RETURNS boolean LANGUAGE plpgsql COST 0.0000001 AS $$
BEGIN
    RAISE NOTICE 'told: %', $1;
    RETURN true;
END
$$;
CREATE FUNCTION told_in_a_claim(text) RETURNS boolean LANGUAGE plpgsql STABLE COST 0.0000001 AS $$
BEGIN
    RAISE NOTICE 'told in a claim or after it: %', $1;
    RETURN true;
END
$$;
SELECT rowbranch.create_branch('policed');
UPDATE secret SET note = 'a4 on main' WHERE id = 4;
SET rowbranch.branch = 'policed';
SET ROLE regress_rb_bob;
INSERT INTO secret VALUES (1, 'bob', 'key 1 is a row of main that bob cannot see');
INSERT INTO secret VALUES (4, 'bob', 'key 4 is a row of the history that bob cannot see');
RESET ROLE;
UPDATE secret SET note = 'a3 on policed' WHERE id = 3;
SET ROLE regress_rb_bob;
SELECT id FROM secret WHERE told(note) ORDER BY id;
INSERT INTO secret VALUES (3, 'bob', 'key 3 is a row of the layer that bob cannot see');
UPDATE secret SET note = note || '+' WHERE told_in_a_claim(note);
DELETE FROM secret WHERE told(note) AND id <> 2;
RESET ROLE;
SELECT * FROM secret ORDER BY id;
DELETE FROM secret WHERE id = 1;
SET ROLE regress_rb_bob;
INSERT INTO secret VALUES (1, 'bob', 'key 1 is free') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING *;
INSERT INTO secret VALUES (4, 'bob', 'key 4 is a row that bob cannot see') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('policed');
DROP TABLE secret;
DROP FUNCTION told(text), told_in_a_claim(text);
DROP OWNED BY regress_rb_bob;
DROP ROLE regress_rb_bob;

CREATE ROLE regress_rb_writer;
GRANT SELECT ON item TO regress_rb_writer;
CREATE ROLE regress_rb_columns;
GRANT SELECT (id, qty) ON item TO regress_rb_columns;
CREATE ROLE regress_rb_stranger;
CREATE SCHEMA elsewhere;
CREATE TABLE elsewhere.kept (id integer PRIMARY KEY, v integer);
INSERT INTO elsewhere.kept VALUES (1, 1);
SELECT rowbranch.enable('elsewhere.kept');
CREATE VIEW kept_view AS SELECT id, v FROM elsewhere.kept;
GRANT SELECT ON kept_view TO regress_rb_stranger;
SELECT rowbranch.create_branch('granted');
SET rowbranch.branch = 'granted';
UPDATE item SET qty = 33 WHERE id = 3;
UPDATE elsewhere.kept SET v = 2;
SET ROLE regress_rb_writer;
SELECT qty FROM item WHERE id = 3;
UPDATE item SET qty = 0 WHERE id = 3;
DELETE FROM item WHERE id = 3;
INSERT INTO item VALUES (77, 7, 'no');
RESET ROLE;
GRANT UPDATE (qty) ON item TO regress_rb_writer;
SET ROLE regress_rb_writer;
UPDATE item SET qty = 0 WHERE id = 3;
UPDATE item SET note = 'no' WHERE id = 3;
RESET ROLE;
GRANT UPDATE (id) ON item TO regress_rb_writer;
SET ROLE regress_rb_writer;
UPDATE item SET id = abs(-3) WHERE id = 3 RETURNING id;
RESET ROLE;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_writer;
SET ROLE regress_rb_writer;
UPDATE item SET id = rowbranch.kept_key('item', 1, 1) WHERE id = 3;
RESET ROLE;
REVOKE USAGE ON SCHEMA rowbranch FROM regress_rb_writer;
SET ROLE regress_rb_writer;
\! psql -X -q -At -c "SET SESSION AUTHORIZATION regress_rb_writer" -c "UPDATE item SET qty = qty WHERE id = 3 RETURNING 'the first write of a session on main, by a role with privileges on the table alone'" -c "SET rowbranch.branch = 'granted'" -c "UPDATE item SET qty = 0 WHERE id = 3 RETURNING 'and its first write on a branch'"
SET ROLE regress_rb_columns;
SELECT id, qty FROM item WHERE id = 3;
SELECT note FROM item WHERE id = 3;
SET ROLE regress_rb_stranger;
SELECT id, qty FROM item WHERE id = 3;
SELECT v FROM kept_view;
RESET ROLE;
SELECT id, qty, note FROM item ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('granted');
DROP VIEW kept_view;
DROP TABLE elsewhere.kept;
DROP SCHEMA elsewhere;
DROP OWNED BY regress_rb_writer, regress_rb_columns, regress_rb_stranger;
DROP ROLE regress_rb_writer, regress_rb_columns, regress_rb_stranger;

CREATE SCHEMA trap;
CREATE FUNCTION trap.eq(integer, integer) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE 'an operator from the search_path of the session ran inside the branch read';
    RETURN $1 OPERATOR(pg_catalog.=) $2;
END
$$;
CREATE OPERATOR trap.= (LEFTARG = integer, RIGHTARG = integer, FUNCTION = trap.eq);
SELECT rowbranch.create_branch('path');
SET search_path = trap, public, pg_catalog;
SET rowbranch.branch = 'path';
UPDATE item SET qty = qty + 1 WHERE id > 3;
SELECT id, qty FROM item WHERE id > 2 ORDER BY id;
RESET search_path;
SELECT id, qty FROM item WHERE id > 2 ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('path');
DROP SCHEMA trap CASCADE;

SELECT rowbranch.create_branch('feature');
SELECT rowbranch.create_branch('main');
SELECT rowbranch.create_branch('');
SELECT rowbranch.create_branch('child', 'nope');
SELECT rowbranch.create_branch('child', 'feature');
SELECT rowbranch.drop_branch('main');
SELECT rowbranch.drop_branch('nope');

SET rowbranch.branch = 'feature';
EXECUTE by_id(3);
SELECT rowbranch.drop_branch('feature');
SELECT rowbranch.drop_branch('child');
SELECT rowbranch.drop_branch('feature');
EXECUTE by_id(3);
RESET rowbranch.branch;
SELECT count(*) FROM :item_layer;
SELECT name, source FROM rowbranch.branch_list ORDER BY name;
SELECT * FROM item ORDER BY id;

CREATE TABLE made (id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, v integer,
                   twice integer GENERATED ALWAYS AS (v * 2) STORED, half integer GENERATED ALWAYS AS (v / 2) VIRTUAL);
INSERT INTO made (v) VALUES (10), (50);
SELECT rowbranch.enable('made');
SELECT rowbranch.create_branch('computed');
UPDATE made SET v = 20 WHERE id = 1;
SET rowbranch.branch = 'computed';
SELECT * FROM made ORDER BY id;
UPDATE made SET v = 30 WHERE id = 1;
DELETE FROM made WHERE id = 2 RETURNING old.v AS old_v, new.v AS new_v, new.half AS new_half, new IS NULL AS new_is_null, (SELECT new.v) AS new_v_inside;
INSERT INTO made (v) VALUES (40) RETURNING *;
INSERT INTO made AS rb_checked (v) VALUES (70) ON CONFLICT (id) DO UPDATE SET id = DEFAULT;
SELECT id, (SELECT m.tableoid::regclass) FROM made m ORDER BY id;
SELECT m.id, inner_row.c FROM made m, LATERAL (SELECT m.ctid AS c) inner_row ORDER BY id;
INSERT INTO made (v) VALUES (41) ON CONFLICT (id) DO UPDATE SET v = excluded.v RETURNING (xmax = 0) AS is_new;
INSERT INTO made (id, v) OVERRIDING SYSTEM VALUE VALUES (2, 60) RETURNING new.v AS new_v, old.v AS old_v, old.twice AS old_twice, old IS NULL AS old_is_null;
SELECT * FROM made ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM made ORDER BY id;
SELECT rowbranch.drop_branch('computed');
SET rowbranch.branch = 'later';
SELECT id, v, twice FROM made ORDER BY id;
RESET rowbranch.branch;

CREATE TABLE covered (id integer, qty integer NOT NULL, PRIMARY KEY (id) INCLUDE (qty));
INSERT INTO covered VALUES (1, 10), (2, 20);
SELECT rowbranch.enable('covered');
SELECT rowbranch.create_branch('wide');
UPDATE covered SET qty = 11 WHERE id = 1;
SET rowbranch.branch = 'wide';
UPDATE covered SET qty = 21 WHERE id = 2;
INSERT INTO covered VALUES (1, 99);
INSERT INTO covered VALUES (1, 12) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING old.qty AS old_qty, new.qty AS new_qty;
INSERT INTO covered VALUES (5, 1), (5, 2), (2, 3) ON CONFLICT DO NOTHING RETURNING id, qty;
SELECT * FROM covered ORDER BY id, qty;
RESET rowbranch.branch;
SELECT rowbranch.disable('covered');
SELECT rowbranch.drop_branch('wide');

CREATE SEQUENCE upsert_keys START 2;
CREATE TABLE upserted (id integer PRIMARY KEY DEFAULT nextval('upsert_keys'), qty integer, note text, code text UNIQUE);
INSERT INTO upserted VALUES (1, 10, 'a', 'c1'), (2, 20, 'b', 'c2'), (3, 30, 'held', 'c3'), (5, 50, 'e', 'c5'), (6, 60, 'f', 'c6');
SELECT rowbranch.enable('upserted');
SELECT rowbranch.create_branch('upserts');
CREATE ROLE regress_rb_inserter;
GRANT SELECT, INSERT ON upserted TO regress_rb_inserter;
SET rowbranch.branch = 'upserts';
UPDATE upserted SET note = 'own' WHERE id = 1;
DELETE FROM upserted WHERE id IN (3, 6);
INSERT INTO upserted (qty, note) VALUES (5, 'drawn') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, qty, note;
SELECT last_value FROM upsert_keys;
INSERT INTO upserted (id, qty, note) VALUES (1, 100, 'u1'), (2, 200, 'u2'), (3, 300, 'u3'), (4, 400, 'u4')
ON CONFLICT (id) DO UPDATE SET qty = upserted.qty + excluded.qty WHERE upserted.note NOT IN ('own', 'held')
RETURNING old.qty AS old_qty, new.id, new.qty, new.note;
INSERT INTO upserted (id, qty, note) VALUES (5, 1, 'kept out'), (6, 600, 'back'), (7, 700, 'first'), (7, 701, 'second')
ON CONFLICT DO NOTHING RETURNING old.id AS old_id, new.id, new.qty, new.note;
INSERT INTO upserted (id, qty, note) VALUES (7, 1, 'twice'), (7, 2, 'twice') ON CONFLICT ON CONSTRAINT upserted_pkey DO UPDATE SET qty = excluded.qty;
INSERT INTO upserted (id, code) VALUES (8, 'c1') ON CONFLICT (code) DO NOTHING;
INSERT INTO upserted (id, qty) VALUES (1, 1) ON CONFLICT (id) DO UPDATE SET id = 9;
SET ROLE regress_rb_inserter;
INSERT INTO upserted (id, qty) VALUES (9, 9) ON CONFLICT (id) DO NOTHING RETURNING id;
INSERT INTO upserted (id, qty) VALUES (9, 90) ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
RESET ROLE;
SELECT id, qty, note FROM upserted ORDER BY id;
RESET rowbranch.branch;
SELECT id, qty, note FROM upserted ORDER BY id;
SELECT pk, op, new_row FROM rowbranch.diff('upserts') ORDER BY pk::text;
SELECT rowbranch.drop_branch('upserts');
REVOKE ALL ON upserted FROM regress_rb_inserter;
DROP ROLE regress_rb_inserter;

CREATE TABLE shelf (id integer PRIMARY KEY, v integer, seen integer);
INSERT INTO shelf VALUES (1, 10, NULL), (2, 20, NULL), (3, 30, NULL), (4, 40, NULL), (5, 50, NULL), (6, 60, NULL);
CREATE TABLE plain_shelf (LIKE shelf INCLUDING ALL);
INSERT INTO plain_shelf SELECT * FROM shelf;
CREATE TABLE crate (id integer PRIMARY KEY, v integer);
INSERT INTO crate VALUES (4, 0), (5, 0);
CREATE TABLE plain_crate (LIKE crate INCLUDING ALL);
INSERT INTO plain_crate SELECT * FROM crate;
CREATE TABLE todo (id integer);
INSERT INTO todo VALUES (1), (2);
CREATE TABLE plain_todo (id integer);
INSERT INTO plain_todo VALUES (1), (2);
CREATE FUNCTION picked_once() RETURNS integer LANGUAGE plpgsql STABLE AS $$ BEGIN RAISE NOTICE 'picked'; RETURN 3; END $$;
SELECT rowbranch.enable('shelf');
SELECT rowbranch.enable('crate');
SELECT rowbranch.create_branch('parts');
CREATE ROLE regress_rb_looker;
GRANT SELECT ON shelf TO regress_rb_looker;
WITH taken AS (DELETE FROM plain_todo RETURNING id)
UPDATE plain_shelf s SET seen = (SELECT count(*) FROM plain_todo) FROM taken WHERE s.id = taken.id RETURNING s.id, s.seen;
WITH u AS (UPDATE plain_shelf SET v = v + 1 WHERE id = 3 RETURNING v) SELECT u.v, (SELECT v FROM plain_shelf WHERE id = 3) AS read_by_the_statement FROM u;
WITH d AS (DELETE FROM plain_shelf WHERE id = 4 RETURNING id), u AS (UPDATE plain_crate c SET v = v + 1 FROM d WHERE c.id = d.id RETURNING c.id, c.v) SELECT * FROM u;
WITH a AS (UPDATE plain_shelf SET v = v + 100 WHERE id = 5 RETURNING v), b AS (UPDATE plain_shelf SET v = v + 1000 WHERE id = 5 RETURNING v)
SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b) AS parts_that_changed_the_row;
WITH i AS (INSERT INTO plain_shelf VALUES (7, 70, NULL) RETURNING id),
     up AS (INSERT INTO plain_shelf VALUES (6, 0, 1), (8, 80, 1) ON CONFLICT (id) DO UPDATE SET seen = excluded.seen RETURNING id, v, seen)
SELECT (SELECT id FROM i) AS inserted, up.* FROM up ORDER BY id;
WITH d AS (DELETE FROM plain_shelf WHERE id = 2 RETURNING v) UPDATE plain_shelf SET v = v + (SELECT v FROM d) WHERE id = 1 RETURNING id, v;
PREPARE plain_bump(integer) AS WITH u AS (UPDATE plain_shelf SET v = v + 1 WHERE id = $1 RETURNING v) SELECT v FROM u;
EXECUTE plain_bump(3);
EXECUTE plain_bump(3);
SET rowbranch.branch = 'parts';
WITH taken AS (DELETE FROM todo RETURNING id)
UPDATE shelf s SET seen = (SELECT count(*) FROM todo) FROM taken WHERE s.id = taken.id RETURNING s.id, s.seen;
UPDATE shelf s SET v = s.v FROM shelf other WHERE s.id = 3 AND other.id = 1 RETURNING s.id, other, (other).v;
DELETE FROM crate c USING shelf s WHERE c.id = -1 AND s.id = c.id RETURNING s;
WITH u AS (UPDATE shelf SET v = v + 1 WHERE id = 3 RETURNING v) SELECT u.v, (SELECT v FROM shelf WHERE id = 3) AS read_by_the_statement FROM u;
WITH d AS (DELETE FROM shelf WHERE id = 4 RETURNING id), u AS (UPDATE crate c SET v = v + 1 FROM d WHERE c.id = d.id RETURNING c.id, c.v) SELECT * FROM u;
WITH a AS (UPDATE shelf SET v = v + 100 WHERE id = 5 RETURNING v), b AS (UPDATE shelf SET v = v + 1000 WHERE id = 5 RETURNING v)
SELECT (SELECT count(*) FROM a) + (SELECT count(*) FROM b) AS parts_that_changed_the_row;
WITH i AS (INSERT INTO shelf VALUES (7, 70, NULL) RETURNING id),
     up AS (INSERT INTO shelf VALUES (6, 0, 1), (8, 80, 1) ON CONFLICT (id) DO UPDATE SET seen = excluded.seen RETURNING id, v, seen)
SELECT (SELECT id FROM i) AS inserted, up.* FROM up ORDER BY id;
WITH d AS (DELETE FROM shelf WHERE id = 2 RETURNING v) UPDATE shelf SET v = v + (SELECT v FROM d) WHERE id = 1 RETURNING id, v;
PREPARE bump(integer) AS WITH u AS (UPDATE shelf SET v = v + 1 WHERE id = $1 RETURNING v) SELECT v FROM u;
EXECUTE bump(3);
EXECUTE bump(3);
SELECT count(*) AS rows_of_the_branch_that_differ_from_the_plain_tables
  FROM ((TABLE shelf EXCEPT TABLE plain_shelf) UNION ALL (TABLE plain_shelf EXCEPT TABLE shelf)
        UNION ALL (SELECT *, 0 FROM crate EXCEPT SELECT *, 0 FROM plain_crate) UNION ALL (SELECT *, 0 FROM plain_crate EXCEPT SELECT *, 0 FROM crate)) AS differing;
WITH pick AS (SELECT picked_once() AS id), u AS (UPDATE shelf s SET seen = 3 FROM pick WHERE s.id = pick.id RETURNING s.id) SELECT * FROM u;
WITH m AS (MERGE INTO shelf s USING (VALUES (1)) g(id) ON s.id = g.id WHEN MATCHED THEN UPDATE SET v = 0 RETURNING s.id) SELECT * FROM m;
WITH k AS (UPDATE shelf SET (id, v) = (SELECT 99, 0) WHERE id = 1 RETURNING id) SELECT * FROM k;
SET ROLE regress_rb_looker;
WITH u AS (UPDATE shelf SET v = 0 WHERE id = 1 RETURNING v) SELECT * FROM u;
RESET ROLE;
SELECT * FROM shelf ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM shelf ORDER BY id;
SELECT * FROM crate ORDER BY id;
SELECT count(*) AS rows_left_to_do FROM todo;
DEALLOCATE bump;
DEALLOCATE plain_bump;
SELECT rowbranch.drop_branch('parts');
REVOKE ALL ON shelf FROM regress_rb_looker;
DROP ROLE regress_rb_looker;
DROP TABLE shelf, crate, todo, plain_shelf, plain_crate, plain_todo;
DROP FUNCTION picked_once();

CREATE TABLE plain_log (id integer);
WITH logged AS (INSERT INTO plain_log AS rb_claim VALUES (1) RETURNING id)
SELECT id, (SELECT count(*) FROM plain_log) AS rows_the_statement_sees FROM logged;

CREATE TABLE planned (id integer PRIMARY KEY, v integer);
INSERT INTO planned SELECT g, 0 FROM generate_series(1, 2000) g;
SELECT rowbranch.enable('planned');
SELECT rowbranch.create_branch('plans');
\set ECHO none
SELECT format('VACUUM %s', layer) FROM rowbranch.enabled WHERE relid = 'planned'::regclass \gexec
\set ECHO all
CREATE FUNCTION lookups_in_the_layer(statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ 'Scan .*on layer_' THEN
      RETURN NEXT CASE WHEN line ~ 'Seq Scan' THEN 'every row of the layer' ELSE 'the key' END;
    END IF;
  END LOOP;
END $$;
SET rowbranch.branch = 'plans';
SELECT DISTINCT lookups_in_the_layer('INSERT INTO planned SELECT g, 1 FROM generate_series(1, 1000) g ON CONFLICT (id) DO UPDATE SET v = excluded.v') AS an_upsert_on_a_layer_vacuumed_empty_reads ORDER BY 1;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('plans');
DROP FUNCTION lookups_in_the_layer(text);

CREATE TABLE grown (id integer PRIMARY KEY, code integer UNIQUE, v integer);
CREATE TABLE booked (room int4range, during daterange, PRIMARY KEY (room, during WITHOUT OVERLAPS));
INSERT INTO grown VALUES (1, 1, 0), (2, 2, 0);
SELECT rowbranch.enable('grown'), rowbranch.enable('booked');
SELECT rowbranch.create_branch('kept_plans');
VACUUM ANALYZE grown, booked;
CREATE FUNCTION rows_expected_of_grown(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
  plan jsonb;
BEGIN
  EXECUTE 'EXPLAIN (FORMAT JSON) ' || statement INTO plan;
  RETURN (SELECT max((step ->> 'Plan Rows')::numeric) FROM jsonb_path_query(plan, 'strict $.** ? (@."Relation Name" == "grown")') AS step);
END $$;
SET rowbranch.branch = 'kept_plans';
SELECT rows_expected_of_grown('SELECT * FROM grown') AS expected_of_a_read, rows_expected_of_grown('UPDATE grown SET v = 1 WHERE v < 5') AS expected_of_an_update;
SET plan_cache_mode = force_generic_plan;
PREPARE one_more (integer) AS INSERT INTO grown VALUES ($1, $1, 0);
PREPARE one_more_or_met (integer) AS INSERT INTO grown VALUES ($1, 1, 0) ON CONFLICT (code) DO UPDATE SET v = grown.v + 1;
PREPARE one_more_booked (integer) AS INSERT INTO booked VALUES (int4range($1, $1, '[]'), '[2026-01-01,2027-01-01)');
PREPARE one_read (integer) AS SELECT v FROM grown WHERE id = $1;
PREPARE one_more_booked_or_met (integer) AS INSERT INTO booked VALUES (int4range($1, $1, '[]'), '[2026-01-01,2027-01-01)') ON CONFLICT DO NOTHING;
EXECUTE one_more(-1);
EXECUTE one_read(1);
EXECUTE one_more_or_met(-2);
EXECUTE one_more_booked(1);
EXECUTE one_more_booked_or_met(3);
\! psql -X -q -c "INSERT INTO grown SELECT g, g, 0 FROM generate_series(10, 9999) g" -c "INSERT INTO booked SELECT int4range(g, g, '[]'), '[2026-01-01,2027-01-01)' FROM generate_series(10, 9999) g"
CREATE FUNCTION rows_read_of(name) RETURNS bigint LANGUAGE sql AS 'SELECT seq_tup_read + idx_tup_fetch FROM pg_stat_xact_user_tables WHERE relname = $1';
BEGIN;
SELECT rows_read_of('grown') AS grown_before, rows_read_of('booked') AS booked_before \gset
EXECUTE one_more(-3);
SELECT rows_read_of('grown') - :grown_before < 100 AS an_insert_planned_on_a_small_table_looks_for_its_key;
EXECUTE one_read(-3);
SELECT rows_read_of('grown') - :grown_before < 100 AS a_read_planned_on_a_small_table_looks_for_its_key;
EXECUTE one_more_or_met(-4);
SELECT rows_read_of('grown') - :grown_before < 100 AS an_upsert_looks_for_its_key;
EXECUTE one_more_booked(2);
SELECT rows_read_of('booked') - :booked_before < 100 AS an_insert_planned_on_an_empty_table_looks_for_its_key;
EXECUTE one_more_booked_or_met(4);
SELECT rows_read_of('booked') - :booked_before < 100 AS an_upsert_planned_on_an_empty_table_looks_for_its_key;
ROLLBACK;
DEALLOCATE ALL;
RESET plan_cache_mode;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('kept_plans');
DROP TABLE grown, booked;
DROP FUNCTION rows_read_of(name), rows_expected_of_grown(text);

CREATE TABLE halved (id integer PRIMARY KEY, next_id integer, v integer);
INSERT INTO halved SELECT g, g, 0 FROM generate_series(1, 10000) g;
CREATE TABLE listed AS SELECT id FROM halved WHERE id > 5000;
CREATE TABLE beside (id integer PRIMARY KEY);
INSERT INTO beside SELECT g FROM generate_series(1, 5000) g;
SELECT rowbranch.enable('halved'), rowbranch.enable('beside');
SELECT rowbranch.create_branch('halves');
SET rowbranch.branch = 'halves';
DELETE FROM halved WHERE id <= 5000;
RESET rowbranch.branch;
\set ECHO none
SELECT format('VACUUM ANALYZE halved, listed, beside, %s', layer) FROM rowbranch.enabled WHERE relid = 'halved'::regclass \gexec
\set ECHO all
SET rowbranch.branch = 'halves';
EXPLAIN (COSTS OFF) UPDATE halved SET v = 1 WHERE EXISTS (SELECT FROM listed WHERE listed.id = halved.id) \g (format=unaligned tuples_only=on) | grep -c 'Nested Loop'
EXPLAIN (COSTS OFF) UPDATE halved SET id = id + 10000 WHERE EXISTS (SELECT FROM listed WHERE listed.id = halved.id) \g (format=unaligned tuples_only=on) | grep -c 'Nested Loop'
EXPLAIN (COSTS OFF) WITH locked AS (SELECT id FROM halved WHERE EXISTS (SELECT FROM listed WHERE listed.id = halved.id) FOR UPDATE) SELECT count(*) FROM locked \g (format=unaligned tuples_only=on) | grep -c 'Nested Loop'
EXPLAIN (COSTS OFF) WITH given AS MATERIALIZED (SELECT 6000 AS id) SELECT id FROM (SELECT one.id FROM halved one JOIN halved other ON other.id = one.next_id WHERE one.id = (SELECT id FROM given) FOR UPDATE OF one, other) locked \g (format=unaligned tuples_only=on) | grep -c 'Index Scan using layer_[0-9]*_pkey'
EXPLAIN (COSTS OFF) WITH given AS MATERIALIZED (SELECT g AS id FROM generate_series(6001, 6200) g) SELECT id FROM (SELECT halved.id FROM given JOIN halved USING (id) FOR UPDATE OF halved) locked \g (format=unaligned tuples_only=on) | grep -c 'Nested Loop'
EXPLAIN (COSTS OFF) SELECT count(*) FROM listed, LATERAL (SELECT FROM halved JOIN beside ON beside.id = halved.next_id WHERE halved.id BETWEEN listed.id AND listed.id + 1 FOR UPDATE OF halved) locked \g (format=unaligned tuples_only=on) | grep -c 'Nested Loop'
EXPLAIN WITH locked AS (SELECT id FROM beside FOR UPDATE) UPDATE halved SET v = 1 WHERE id BETWEEN 6000 AND 6009 \g (format=unaligned tuples_only=on) | grep -c 'Scan .*on layer_[0-9]* .*rows=[0-9]\{4\} '
EXPLAIN WITH changed AS (UPDATE halved SET v = 2 WHERE id > 7000 RETURNING id) UPDATE halved SET v = 1 WHERE id BETWEEN 6000 AND 6009 \g (format=unaligned tuples_only=on) | grep -c 'Scan .*on layer_[0-9]* .*rows=[0-9]\{4\} '
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('halves');
DROP TABLE halved, listed, beside;

CREATE TABLE sought (id integer PRIMARY KEY, grp integer NOT NULL, v integer NOT NULL);
INSERT INTO sought SELECT g, g % 10, 0 FROM generate_series(1, 200) g;
CREATE INDEX sought_grp ON sought (grp);
SELECT rowbranch.enable('sought');
SELECT rowbranch.create_branch('seen_by_analyze');
SET rowbranch.branch = 'seen_by_analyze';
UPDATE sought SET v = 1 WHERE id <= 100;
RESET rowbranch.branch;
\set ECHO none
SELECT format('ANALYZE %s, %s', layer, layer_history) FROM rowbranch.enabled WHERE relid = 'sought'::regclass \gexec
\set ECHO all
SELECT rowbranch.create_branch('made_later');
SET rowbranch.branch = 'made_later';
UPDATE sought SET v = 2 WHERE id <= 100;
UPDATE sought SET v = 3 WHERE id <= 100;
CREATE FUNCTION indexes_the_layer_is_read_by(statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ 'Scan .*on l(ayer|hist)_' THEN
      RETURN NEXT CASE WHEN line ~ 'using l(ayer|hist)_[0-9]+_p?key on' THEN 'the index of the key'
                       WHEN line ~ '_copy_' THEN 'the copy of another index' ELSE 'no index' END;
    END IF;
  END LOOP;
END $$;
SELECT DISTINCT indexes_the_layer_is_read_by('SELECT v FROM sought WHERE id = 3') AS a_read_by_key_on_a_branch_made_after_the_analyze_uses ORDER BY 1;
SELECT DISTINCT indexes_the_layer_is_read_by('UPDATE sought SET v = 4 WHERE id = 3') AS an_update_by_key_on_that_branch_uses ORDER BY 1;
RESET rowbranch.branch;
SELECT a.attrelid::regclass::text ~ '^rowbranch_storage.layer_' AS layer, a.attstattarget AS statistics_kept_of_the_layer_number
  FROM pg_attribute a JOIN rowbranch.enabled e ON a.attrelid IN (e.layer, e.layer_history)
 WHERE e.relid = 'sought'::regclass AND a.attname = 'rb_layer' ORDER BY 1;
SELECT s.tablename ~ '^layer_' AS layer, s.n_distinct AS layer_numbers_the_planner_assumes, s.most_common_vals IS NULL AS no_number_listed
  FROM pg_stats s JOIN rowbranch.enabled e ON format('%I.%I', s.schemaname, s.tablename)::regclass IN (e.layer, e.layer_history)
 WHERE e.relid = 'sought'::regclass AND s.attname = 'rb_layer' ORDER BY 1;
SELECT rowbranch.drop_branch('seen_by_analyze');
SELECT rowbranch.drop_branch('made_later');
DROP FUNCTION indexes_the_layer_is_read_by(text);

CREATE TYPE shelf AS ENUM ('north', 'south');
CREATE DOMAIN part_name AS varchar(8);
CREATE TABLE parted (doc shelf, part part_name, v integer, PRIMARY KEY (doc, part));
INSERT INTO parted SELECT (ARRAY['north', 'south'])[g % 2 + 1]::shelf, 'p' || g, 0 FROM generate_series(1, 2000) g;
SELECT rowbranch.enable('parted');
SELECT rowbranch.create_branch('read_by_key');
CREATE FUNCTION pg_temp.plan_of(statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY EXECUTE 'EXPLAIN (COSTS OFF) ' || statement; END $$;
SET rowbranch.branch = 'read_by_key';
SELECT count(*) FILTER (WHERE line ~ 'north' AND line ~ 'p80') AS lookups_by_the_key_the_statement_gives, count(*) FILTER (WHERE NOT (line ~ 'north' AND line ~ 'p80')) AS lookups_by_less
  FROM pg_temp.plan_of('SELECT v FROM parted WHERE doc = ''north'' AND part = ''p80''') AS line WHERE line ~ 'Index Cond';
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('read_by_key');
SELECT rowbranch.same_key('1 day'::interval, '24 hours') AS equal_as_the_type_has_it, rowbranch.same_key('a'::text, 'b') AS equal_when_different;
SELECT rowbranch.same_key(doc, doc) FROM (VALUES ('1'::json), ('2')) AS typed(doc);

CREATE TABLE tallied (id integer PRIMARY KEY, grp integer NOT NULL, v integer NOT NULL);
INSERT INTO tallied SELECT g, g % 2000, 0 FROM generate_series(1, 20000) g;
CREATE INDEX tallied_grp ON tallied (grp);
SELECT rowbranch.enable('tallied');
SELECT rowbranch.create_branch('half_written');
SET rowbranch.branch = 'half_written';
UPDATE tallied SET v = 1 WHERE id % 10 = 0;
RESET rowbranch.branch;
VACUUM (ANALYZE) tallied;
\set ECHO none
SELECT format('VACUUM (ANALYZE) %s, %s', layer, layer_history) FROM rowbranch.enabled WHERE relid = 'tallied'::regclass \gexec
\set ECHO all
CREATE FUNCTION rows_read_from_the_layer(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
  line text;
  scanned text[];
  rows_read numeric := 0;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF, SUMMARY OFF) ' || statement LOOP
    scanned := regexp_match(line, 'Scan.* on l(?:ayer|hist)_[0-9]+ .*actual rows=([0-9.]+) loops=([0-9]+)');
    IF scanned IS NOT NULL THEN
      rows_read := rows_read + scanned[1]::numeric * scanned[2]::numeric;
    END IF;
  END LOOP;
  RETURN trim_scale(rows_read + (SELECT probes + keys_in_order + keys_whole FROM rowbranch.hidden_keys_read()));
END $$;
SET rowbranch.branch = 'half_written';
SELECT count(*) AS rows_of_the_branch_in_the_layer FROM tallied WHERE v = 1;
SELECT rows_read_from_the_layer('SELECT count(*) FROM tallied WHERE grp = 7') <= 60 AS a_count_of_ten_inherited_rows_reads_few_rows_of_the_layer;
SELECT rows_read_from_the_layer('SELECT count(*) FROM tallied WHERE grp = 10') <= 60 AS a_count_of_ten_rows_of_the_branch_likewise;
SELECT rows_read_from_the_layer('UPDATE tallied SET v = 2 WHERE grp = 9') <= 60 AS an_update_of_ten_inherited_rows_likewise;
SELECT rows_read_from_the_layer('UPDATE tallied SET v = 1 WHERE id = 10') AS read_by_an_update_of_one_row_of_the_branch,
       rows_read_from_the_layer('INSERT INTO tallied VALUES (10, 10, 1) ON CONFLICT (id) DO UPDATE SET v = 1') AS read_by_an_upsert_of_it;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('half_written');
DROP FUNCTION rows_read_from_the_layer(text);

CREATE TABLE ledger (id integer PRIMARY KEY, amount integer, twice integer GENERATED ALWAYS AS (amount * 2) STORED);
INSERT INTO ledger VALUES (1, 10), (2, 20);
SELECT rowbranch.enable('ledger');
CREATE TABLE plain_ledger (id integer PRIMARY KEY, amount integer, twice integer GENERATED ALWAYS AS (amount * 2) STORED);
INSERT INTO plain_ledger VALUES (1, 11), (3, 30);
CREATE TABLE docket (id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, label text);
INSERT INTO docket (label) VALUES ('a'), ('b');
SELECT rowbranch.enable('docket');
CREATE TABLE plain_docket (id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY, label text);
INSERT INTO plain_docket (label) VALUES ('a'), ('b');
SELECT rowbranch.create_branch('copied');
CREATE ROLE regress_rb_copier;
SET rowbranch.branch = 'copied';
UPDATE ledger SET amount = 11 WHERE id = 1;
DELETE FROM ledger WHERE id = 2;
INSERT INTO ledger VALUES (3, 30);
COPY plain_ledger TO STDOUT;
COPY ledger TO STDOUT;
COPY plain_ledger (amount, id) TO STDOUT (FORMAT csv, HEADER);
COPY ledger (amount, id) TO STDOUT (FORMAT csv, HEADER);
COPY plain_ledger (twice) TO STDOUT;
COPY ledger (twice) TO STDOUT;
SET ROLE regress_rb_copier;
COPY ledger TO STDOUT;
RESET ROLE;
COPY plain_ledger FROM STDIN;
4	40
2	22
\.
COPY ledger FROM STDIN;
4	40
2	22
\.
COPY plain_ledger (id) FROM STDIN;
5
\.
COPY ledger (id) FROM STDIN;
5
\.
COPY plain_ledger FROM STDIN;
6	60
1	99
\.
COPY ledger FROM STDIN;
6	60
1	99
\.
COPY plain_ledger FROM STDIN WHERE id > 7;
7	70
8	80
\.
COPY ledger FROM STDIN WHERE id > 7;
7	70
8	80
\.
COPY plain_ledger FROM PROGRAM 'echo 1' WHERE twice > 0;
COPY ledger FROM PROGRAM 'echo 1' WHERE twice > 0;
COPY plain_ledger (id, amount) FROM STDIN (FORMAT csv, HEADER, ON_ERROR ignore);
id,amount
9,90
x,1
10,100
\.
COPY ledger (id, amount) FROM STDIN (FORMAT csv, HEADER, ON_ERROR ignore);
id,amount
9,90
x,1
10,100
\.
CREATE FUNCTION rows_reported_by(copy text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
  reported bigint;
BEGIN
  EXECUTE copy;
  GET DIAGNOSTICS reported = ROW_COUNT;
  RETURN reported;
END $$;
SELECT rows_reported_by($$COPY plain_ledger (id, amount) FROM PROGRAM 'echo 11,110; echo 13,130' (FORMAT csv) WHERE id < 13$$);
SELECT rows_reported_by($$COPY ledger (id, amount) FROM PROGRAM 'echo 11,110; echo 13,130' (FORMAT csv) WHERE id < 13$$);
DROP FUNCTION rows_reported_by(text);
COPY plain_ledger (id, amount) FROM PROGRAM 'echo 14,140' (FORMAT csv, FREEZE);
COPY ledger (id, amount) FROM PROGRAM 'echo 14,140' (FORMAT csv, FREEZE);
COPY plain_docket (label) FROM STDIN;
c
d
\.
COPY docket (label) FROM STDIN;
c
d
\.
COPY plain_docket FROM STDIN;
10	e
\.
COPY docket FROM STDIN;
10	e
\.
GRANT SELECT ON ledger, plain_ledger, docket, plain_docket TO regress_rb_copier;
SET ROLE regress_rb_copier;
COPY plain_docket (label) FROM PROGRAM 'echo f';
COPY docket (label) FROM PROGRAM 'echo f';
RESET ROLE;
GRANT pg_execute_server_program TO regress_rb_copier;
SET ROLE regress_rb_copier;
COPY plain_docket (label) FROM PROGRAM 'echo f';
COPY docket (label) FROM PROGRAM 'echo f';
RESET ROLE;
COPY plain_docket (label) FROM PROGRAM 'echo f';
COPY docket (label) FROM PROGRAM 'echo f';
ALTER TABLE ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE plain_ledger ENABLE ROW LEVEL SECURITY;
GRANT INSERT ON ledger, plain_ledger TO regress_rb_copier;
SET ROLE regress_rb_copier;
COPY plain_ledger (id, amount) FROM PROGRAM 'echo 12,120' (FORMAT csv);
COPY ledger (id, amount) FROM PROGRAM 'echo 12,120' (FORMAT csv);
RESET ROLE;
SELECT id, amount, twice FROM ledger ORDER BY id;
SELECT id, label FROM docket ORDER BY id;
SELECT (SELECT count(*) FROM ((TABLE ledger EXCEPT TABLE plain_ledger) UNION ALL (TABLE plain_ledger EXCEPT TABLE ledger)) differing) AS ledger_rows_that_differ_from_the_plain_table,
       (SELECT count(*) FROM ((TABLE docket EXCEPT TABLE plain_docket) UNION ALL (TABLE plain_docket EXCEPT TABLE docket)) differing) AS docket_rows_that_differ_from_the_plain_table;
RESET rowbranch.branch;
COPY ledger TO STDOUT;
COPY docket TO STDOUT;
COPY ledger (id, amount) FROM STDIN;
5	50
\.
SELECT id, amount, twice FROM ledger ORDER BY id;
SELECT rowbranch.drop_branch('copied');
DROP TABLE ledger, plain_ledger, docket, plain_docket;
DROP ROLE regress_rb_copier;

CREATE TABLE moved (id integer PRIMARY KEY, gone integer, v text, n integer DEFAULT 0, twice integer GENERATED ALWAYS AS (n * 2) STORED);
ALTER TABLE moved DROP COLUMN gone;
INSERT INTO moved (id, v, n) SELECT i, 'v' || i, i * 10 FROM generate_series(1, 6) i;
INSERT INTO moved (id, v) VALUES (90, 'kept');
CREATE TABLE paired (a integer, b numeric, note text, PRIMARY KEY (a, b));
INSERT INTO paired VALUES (1, 1.0, 'p11'), (1, 2.0, 'p12'), (2, 1.0, 'p21');
CREATE SEQUENCE moved_key START 500;
CREATE ROLE regress_rb_mover;
GRANT SELECT, UPDATE (v) ON moved TO regress_rb_mover;
ALTER TABLE moved ENABLE ROW LEVEL SECURITY;
CREATE POLICY some_rows ON moved TO regress_rb_mover USING (v <> 'kept') WITH CHECK (id < 3000);
CREATE VIEW moved_seen AS SELECT id, v, 'seen'::text AS how FROM moved;
SELECT rowbranch.enable('moved');
SELECT rowbranch.enable('paired');
SELECT rowbranch.create_branch('rekeyed');
SET rowbranch.branch = 'rekeyed';
\set QUIET off
UPDATE moved SET id = 3 WHERE id = 1;
UPDATE moved SET id = 70 WHERE id = 1 RETURNING id, new.id AS new_id, moved, twice, (SELECT count(*) FROM moved a, moved b WHERE a.id = 1 AND b.id < moved.id) AS rows_under_the_new_key_before;
SELECT (SELECT v FROM moved WHERE id = 70) AS at_the_new_key, (SELECT count(*) FROM moved WHERE id = 1) AS rows_at_the_old_key;
SET compute_query_id = on;
CREATE FUNCTION pg_temp.explained(options text, statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY EXECUTE format('EXPLAIN (%s) %s', options, statement); END $$;
SELECT count(*) FILTER (WHERE line LIKE 'Query Identifier:%') AS query_identifiers_of_an_update_of_a_key,
       count(*) FILTER (WHERE line ~ ' on rowbranch_storage\.layer_[0-9]+ l(_[0-9]+)?$' OR line ~ 'rowbranch\.is_inherited\(.*\.layer_') AS reads_of_the_layer_for_what_the_branch_inherits
  FROM pg_temp.explained('VERBOSE, COSTS OFF', 'UPDATE moved SET id = 71 WHERE id = 70') AS line;
RESET compute_query_id;
SELECT count(*) FILTER (WHERE line ~ '^Insert on .* \(actual rows=6(\.00)? loops=1\)$') AS inserts_that_count_the_rows_put,
       count(*) FILTER (WHERE line ~ 'CTE Scan on .* loops=2\)$') AS reads_of_the_rows_moved_that_ran_twice
  FROM pg_temp.explained('ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF, SUMMARY OFF', 'UPDATE moved SET id = id WHERE id < 90 RETURNING id') AS line;
INSERT INTO moved (id, v) VALUES (1, 'again');
DELETE FROM moved WHERE id = 6;
UPDATE moved SET id = 6, n = n + 1 WHERE id = 2 RETURNING *;
UPDATE moved SET id = 9 - id WHERE id IN (4, 5);
UPDATE moved SET id = id + 1 WHERE id < 90;
SELECT * FROM moved ORDER BY id;
SELECT rowbranch.create_branch('rekeyed_then', 'rekeyed');
UPDATE moved SET id = 50 WHERE id IN (5, 6);
UPDATE moved SET id = 5 WHERE id = 6;
UPDATE moved SET id = id, v = 'same key' WHERE id = 5 RETURNING v;
UPDATE moved SET id = 5 WHERE id = 999;
UPDATE moved m SET id = o.new_id, v = m.v || o.tag FROM (VALUES (2, 20, '+a'), (71, 72, '+b')) AS o(old_id, new_id, tag) WHERE m.id = o.old_id RETURNING id, v;
WITH x AS (SELECT 40 AS new_id, 4 AS old_id) UPDATE moved SET id = x.new_id FROM x WHERE id = x.old_id RETURNING id, (SELECT new_id FROM x) AS again;
WITH u AS (UPDATE moved SET id = id + 100 WHERE id = 5 RETURNING old.id AS old_id, id, v) SELECT * FROM u;
WITH rb_moved AS (SELECT 1 AS one), u AS (UPDATE moved SET id = id + 1 WHERE id = 105 RETURNING id) SELECT * FROM u, rb_moved;
BEGIN;
WITH put AS (INSERT INTO moved (id, v) VALUES (107, 'put') RETURNING v AS rb_carried) UPDATE moved SET id = id + 2 FROM put WHERE id = 106 RETURNING id, rb_carried;
ROLLBACK;
UPDATE moved SET id = nextval('moved_key') WHERE id IN (6, 7) RETURNING id;
SELECT last_value FROM moved_key;
UPDATE moved SET (id, v) = (SELECT 77, 'm') WHERE id = 20;
UPDATE moved SET id = 77, n = 7 WHERE id = 20 RETURNING old.id AS old_id, id, old.twice AS old_twice, twice, old, new, (SELECT max(b) FROM paired WHERE a < old.id) AS found_by_the_old_key;
UPDATE moved_seen SET id = 78 WHERE id = 77 RETURNING old.how AS old_how, how, old;
UPDATE moved m SET id = 20, n = 0 FROM moved s LEFT JOIN paired p ON p.a = s.id WHERE m.id = 78 AND s.id = m.id RETURNING old.n AS old_n, s.id AS read_id, s, (s).v, p, p.note IS NULL AS no_pair;
DO $$
DECLARE
    moved_rows bigint;
BEGIN
    UPDATE moved SET id = id + 1000 WHERE id > 100;
    GET DIAGNOSTICS moved_rows = ROW_COUNT;
    RAISE NOTICE 'moved % rows of rekeyed', moved_rows;
END
$$;
SET plan_cache_mode = force_generic_plan;
PREPARE shift(integer, integer) AS UPDATE moved SET id = $2 WHERE id = $1 RETURNING id;
EXECUTE shift(20, 21);
CREATE FUNCTION pg_temp.held_on_the_lock_of(branch name) RETURNS SETOF text LANGUAGE sql AS $$ SELECT l.mode FROM pg_locks l JOIN rowbranch.branch_list b ON b.name = branch WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.relation = ('rowbranch.branch_' || b.layer)::regclass ORDER BY 1 $$;
BEGIN;
EXECUTE shift(21, 1);
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_kept_plan_of_an_update_of_a_key;
COMMIT;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SAVEPOINT before_the_move;
UPDATE moved SET id = 9 WHERE id = 1;
ROLLBACK TO before_the_move;
UPDATE moved SET id = 8 WHERE id = 1;
SELECT v FROM moved WHERE id = 8;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_an_update_of_a_key;
UPDATE moved SET id = 9 WHERE id = 8;
COMMIT;
BEGIN;
DO $$ BEGIN EXECUTE 'EXPLAIN UPDATE moved SET n = n WHERE false'; EXECUTE 'EXPLAIN (ANALYZE) SELECT count(*) FROM moved'; END $$;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_statements_that_run_no_write;
PREPARE reads_moved AS SELECT count(*) FROM moved;
PREPARE writes_moved AS UPDATE moved SET n = n WHERE false;
CREATE TEMP TABLE unbranched (id integer);
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) EXECUTE reads_moved'; EXECUTE 'EXPLAIN (ANALYZE) CREATE TEMP TABLE made_under_explain AS SELECT count(*) FROM moved'; EXECUTE 'EXPLAIN (ANALYZE) INSERT INTO unbranched VALUES (1)'; END $$;
CREATE TEMP TABLE made_by_execute AS EXECUTE reads_moved;
CREATE TEMP TABLE made_beside_a_write AS WITH w AS (INSERT INTO unbranched VALUES (2) RETURNING id) SELECT id FROM w;
COPY (INSERT INTO unbranched VALUES (3) RETURNING id) TO STDOUT;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_writes_of_a_table_without_branches;
COPY (UPDATE moved SET n = n WHERE false RETURNING id) TO STDOUT;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_copy_of_a_write;
COMMIT;
BEGIN;
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) EXECUTE writes_moved'; END $$;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_prepared_write_under_explain;
ROLLBACK;
BEGIN;
COPY (WITH w AS (UPDATE moved SET n = n WHERE false RETURNING id) SELECT id FROM w) TO STDOUT;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_copy_with_a_write;
ROLLBACK;
BEGIN;
CREATE TEMP TABLE made_beside_a_write_of_moved AS WITH w AS (UPDATE moved SET n = n WHERE false RETURNING id) SELECT id FROM w;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_create_table_as_with_a_write;
ROLLBACK;
CREATE TEMP VIEW moved_through AS SELECT * FROM moved;
BEGIN;
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) UPDATE moved_through SET n = n WHERE false'; END $$;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_write_through_a_view;
ROLLBACK;
CREATE RULE touches_moved AS ON INSERT TO unbranched DO ALSO UPDATE moved SET n = n WHERE false;
BEGIN;
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) INSERT INTO unbranched VALUES (4)'; END $$;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_write_of_a_table_with_rules;
ROLLBACK;
DROP RULE touches_moved ON unbranched;
CREATE SCHEMA beside;
CREATE TABLE beside.moved (id integer PRIMARY KEY, n integer);
SET search_path = beside, public;
PREPARE writes_the_moved_of_the_path AS UPDATE moved SET n = n WHERE false;
RESET search_path;
BEGIN;
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) EXECUTE writes_the_moved_of_the_path'; END $$;
SELECT pg_temp.held_on_the_lock_of('rekeyed') AS held_by_a_write_prepared_under_another_search_path;
ROLLBACK;
DROP SCHEMA beside CASCADE;
DROP VIEW moved_through;
DROP TABLE unbranched, made_under_explain, made_by_execute, made_beside_a_write;
DEALLOCATE reads_moved;
DEALLOCATE writes_moved;
DEALLOCATE writes_the_moved_of_the_path;
UPDATE paired SET b = b + 1 WHERE a = 1 RETURNING old.b AS old_b, b, note;
UPDATE paired SET b = 1.00 WHERE a = 2 RETURNING old.b AS old_b, b;
WITH i AS (INSERT INTO paired VALUES (3, 3.0, 'p33') RETURNING a) UPDATE moved SET id = id + (SELECT a FROM i) WHERE id = 40 RETURNING id;
UPDATE moved SET n = 1 WHERE id = 90;
SET ROLE regress_rb_mover;
UPDATE moved SET id = 2 WHERE id = 40;
RESET ROLE;
RESET rowbranch.branch;
GRANT UPDATE (id) ON moved TO regress_rb_mover;
SET rowbranch.branch = 'rekeyed';
SET ROLE regress_rb_mover;
UPDATE moved SET id = 3500 WHERE id = 9;
EXECUTE shift(9, 3500);
UPDATE moved SET id = 90 WHERE id = 9;
UPDATE moved SET id = 91 WHERE id = 90;
UPDATE moved SET id = 2 WHERE id = 9;
RESET ROLE;
RESET plan_cache_mode;
DEALLOCATE shift;
\set QUIET on
SELECT * FROM moved ORDER BY id;
SELECT * FROM paired ORDER BY a, b;
SET rowbranch.branch = 'rekeyed_then';
SELECT * FROM moved ORDER BY id;
RESET rowbranch.branch;
SELECT * FROM moved ORDER BY id;
SELECT rowbranch.drop_branch('rekeyed_then');
SELECT tbl, pk, op FROM rowbranch.diff('rekeyed') ORDER BY tbl::text, pk::text;
SELECT rowbranch.merge('rekeyed');
SELECT * FROM moved ORDER BY id;
SELECT * FROM paired ORDER BY a, b;
SELECT rowbranch.drop_branch('rekeyed');
DROP VIEW moved_seen;
DROP TABLE moved, paired;
DROP SEQUENCE moved_key;
DROP ROLE regress_rb_mover;
CREATE TABLE doubled (id integer GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, a integer NOT NULL, note text);
INSERT INTO doubled (a, note) VALUES (1, 'n1'), (2, 'n2'), (3, 'n3');
SELECT rowbranch.enable('doubled');
SELECT rowbranch.create_branch('doubles');
SET rowbranch.branch = 'doubles';
UPDATE doubled SET a = 2 WHERE id = 6;
UPDATE doubled SET a = 7 WHERE id = 6 RETURNING old.id AS old_id, id, old.note;
INSERT INTO doubled (a, note) VALUES (1, 'again') ON CONFLICT (id) DO UPDATE SET a = 5;
MERGE INTO doubled USING (VALUES (2)) AS found(id) ON doubled.id = found.id WHEN MATCHED THEN UPDATE SET a = 5;
INSERT INTO doubled (a, note) VALUES (1, 'taken'), (4, 'new') ON CONFLICT (id) DO UPDATE SET note = excluded.note;
INSERT INTO doubled (a, note) VALUES (2, 'skipped'), (5, 'new'), (5, 'twice') ON CONFLICT DO NOTHING;
SELECT * FROM doubled ORDER BY id;
RESET rowbranch.branch;
SELECT tbl, pk, op FROM rowbranch.diff('doubles') ORDER BY pk::text;
SELECT rowbranch.merge('doubles');
SELECT * FROM doubled ORDER BY id;
SELECT rowbranch.drop_branch('doubles');
DROP TABLE doubled;
CREATE TABLE paired (tenant integer, a integer NOT NULL, code text COLLATE "POSIX" NOT NULL, note text,
                     twice bigint GENERATED ALWAYS AS (a * 2) STORED, tag text COLLATE "C" GENERATED ALWAYS AS (code) STORED,
                     PRIMARY KEY (tenant, twice, tag));
INSERT INTO paired (tenant, a, code, note) VALUES (1, 1, 'x', 'n1'), (1, 2, 'x', 'n2'), (2, 1, 'x', 'n3');
CREATE TABLE from_itself (id integer PRIMARY KEY, made_in bigint GENERATED ALWAYS AS (tableoid::bigint) STORED);
SELECT rowbranch.enable('from_itself');
SELECT rowbranch.enable('paired');
ALTER TABLE paired ADD COLUMN made_in bigint GENERATED ALWAYS AS (tableoid::bigint) VIRTUAL;
SELECT rowbranch.create_branch('pairs');
SET rowbranch.branch = 'pairs';
UPDATE paired p SET note = p.note || o.v FROM (VALUES (1, '+'), (1, '+'), (2, '-')) AS o(k, v) WHERE o.k = p.a;
INSERT INTO paired (tenant, a, code, note) VALUES (1, 1, 'x', 'taken'), (3, 1, 'x', 'new')
    ON CONFLICT (tenant, twice, tag) DO UPDATE SET note = excluded.note;
WITH more (tenant, a, code, note) AS (VALUES (3, 1, 'x', ', then taken'), (4, 1, 'x', 'new'))
INSERT INTO paired (tenant, a, code, note) SELECT * FROM more
    ON CONFLICT (tenant, twice, tag) DO UPDATE SET note = paired.note || excluded.note;
UPDATE paired SET code = 'y' WHERE tenant = 1;
SELECT * FROM paired ORDER BY tenant, twice, tag;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('pairs');
DROP TABLE paired, from_itself;
CREATE TABLE slid (id integer PRIMARY KEY);
CREATE VIEW slid_low AS SELECT * FROM slid WHERE id < 5000 WITH CHECK OPTION;
CREATE VIEW slid_low_cascaded AS SELECT * FROM slid_low WITH CASCADED CHECK OPTION;
CREATE FUNCTION slid_rows() RETURNS bigint LANGUAGE plpgsql AS $$ BEGIN RETURN (SELECT count(*) FROM slid); END $$;
INSERT INTO slid VALUES (1), (2), (3);
SELECT rowbranch.enable('slid');
SELECT rowbranch.create_branch('slides');
SET rowbranch.branch = 'slides';
WITH unread AS (UPDATE slid SET id = 11 WHERE id = 1) SELECT 1 AS one;
WITH read_in_part AS (UPDATE slid SET id = id + 20 WHERE id IN (2, 3) RETURNING id)
SELECT count(*) AS rows_read FROM (SELECT * FROM read_in_part LIMIT 1) first_row;
SELECT * FROM slid ORDER BY id;
CREATE FUNCTION run_stopped_after(statement text, row_limit integer) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'run_stopped_after';
SELECT run_stopped_after('UPDATE slid SET id = id + 100 RETURNING old.id', 2);
SELECT run_stopped_after('UPDATE slid SET id = id + 100 WHERE id = 11 RETURNING id', 1) AS rows_of_a_limit_reached_at_the_last_row;
SELECT run_stopped_after('UPDATE slid SET id = id + 100 WHERE id < 100 RETURNING id', 3) AS rows_of_a_limit_not_reached;
SELECT run_stopped_after('UPDATE slid SET id = id + 1000', 1) AS rows_of_a_statement_that_returns_none;
DO $$ DECLARE moved_to integer; BEGIN UPDATE slid SET id = 1 WHERE id = 1111 RETURNING id INTO moved_to; RAISE NOTICE 'moved to %', moved_to; END $$;
CREATE ROLE regress_rb_viewer;
GRANT SELECT, INSERT, UPDATE ON slid_low, slid_low_cascaded TO regress_rb_viewer;
SET ROLE regress_rb_viewer;
\set VERBOSITY default
UPDATE slid_low SET id = 9000 WHERE id = 1;
UPDATE slid_low SET id = id WHERE id = 1;
UPDATE slid_low_cascaded SET id = 9000 WHERE id = 1;
UPDATE slid_low_cascaded SET id = id WHERE id = 1;
UPDATE slid_low SET id = NULL WHERE id = 1;
INSERT INTO slid_low VALUES (9000);
\set VERBOSITY terse
RESET ROLE;
UPDATE slid SET id = id + slid_rows();
SELECT slid_rows() AS rows_read_after_a_refused_statement;
BEGIN;
UPDATE slid SET id = id + 1;
SELECT slid_rows() AS rows_read_after_an_update_of_a_key_in_the_transaction;
SAVEPOINT before_the_refused_statement;
UPDATE slid SET id = id + slid_rows();
ROLLBACK TO before_the_refused_statement;
SELECT slid_rows() AS rows_read_after_the_rollback_to_a_savepoint;
ROLLBACK;
SELECT * FROM slid ORDER BY id;
CREATE FUNCTION merges_slides() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN PERFORM rowbranch.merge('slides'); RETURN 0; END $$;
UPDATE slid SET id = id + 100 + merges_slides();
DROP FUNCTION merges_slides();
CREATE FUNCTION counts_slid_after_a_caught_error() RETURNS integer LANGUAGE plpgsql AS $$ BEGIN BEGIN PERFORM 1 / 0; EXCEPTION WHEN division_by_zero THEN NULL; END; RETURN (SELECT count(*) FROM slid) * 0; END $$;
UPDATE slid SET id = id + 100 + counts_slid_after_a_caught_error();
DROP FUNCTION counts_slid_after_a_caught_error();
RESET rowbranch.branch;
SELECT count(*) AS rows_of_slid_on_main FROM slid;
SELECT rowbranch.drop_branch('slides');
DROP VIEW slid_low_cascaded, slid_low;
DROP ROLE regress_rb_viewer;
DROP TABLE slid;
DROP FUNCTION run_stopped_after(text, integer), slid_rows();
CREATE TABLE wiped (id integer PRIMARY KEY);
INSERT INTO wiped VALUES (1), (2);
CREATE TABLE falls (id integer PRIMARY KEY);
INSERT INTO falls VALUES (1), (2), (3);
CREATE TABLE fallen (id integer PRIMARY KEY REFERENCES falls ON DELETE CASCADE);
INSERT INTO fallen VALUES (1), (2), (3);
CREATE TABLE fallen_kept (id integer PRIMARY KEY REFERENCES falls ON DELETE CASCADE);
INSERT INTO fallen_kept VALUES (3);
CREATE TABLE fell (id integer);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['wiped', 'fallen_kept']::regclass[]) t;
CREATE FUNCTION wipes() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN DELETE FROM wiped; RETURN OLD; END $$;
CREATE FUNCTION wiped_rows() RETURNS bigint LANGUAGE sql AS 'SELECT count(*) FROM wiped';
CREATE TRIGGER wipes BEFORE DELETE ON fallen FOR EACH ROW EXECUTE FUNCTION wipes();
SELECT rowbranch.create_branch('falling');
SET rowbranch.branch = 'falling';
DELETE FROM falls WHERE id = 1;
DELETE FROM fallen WHERE id = 1;
SELECT count(*) AS rows_of_wiped_on_the_branch FROM wiped;
CREATE OR REPLACE FUNCTION wipes() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'rows of wiped: %', wiped_rows(); RETURN OLD; END $$;
DELETE FROM falls WHERE id = 2;
DROP TRIGGER wipes ON fallen;
CREATE RULE noted AS ON DELETE TO fallen DO ALSO INSERT INTO wiped VALUES (OLD.id + 10);
DELETE FROM falls WHERE id = 3;
DELETE FROM fallen WHERE id = 3;
DROP RULE noted ON fallen;
CREATE RULE noted_instead AS ON DELETE TO fallen WHERE OLD.id > 1 DO INSTEAD INSERT INTO wiped VALUES (OLD.id + 20);
DELETE FROM falls WHERE id = 2;
DROP RULE noted_instead ON fallen;
CREATE RULE counted AS ON DELETE TO fallen DO ALSO INSERT INTO fell SELECT count(*) FROM wiped;
DELETE FROM falls WHERE id = 2;
DROP RULE counted ON fallen;
CREATE RULE stays_while_wiped_has_rows AS ON DELETE TO fallen WHERE (SELECT count(*) FROM wiped) > 0 DO INSTEAD NOTHING;
DELETE FROM falls WHERE id = 2;
DROP RULE stays_while_wiped_has_rows ON fallen;
CREATE RULE tells AS ON DELETE TO fallen_kept DO ALSO INSERT INTO fell VALUES (OLD.id);
DELETE FROM falls WHERE id = 3;
DROP RULE tells ON fallen_kept;
SELECT id AS written_on_the_branch_by_a_rule_outside_a_key_action FROM wiped ORDER BY id;
SELECT (SELECT count(*) FROM falls) AS rows_of_falls_after_five_refusals, (SELECT count(*) FROM fell) AS rows_told;
DELETE FROM falls WHERE id = 3;
SELECT count(*) AS rows_of_fallen_kept_on_the_branch FROM fallen_kept;
CREATE RULE noted AS ON DELETE TO fallen DO ALSO INSERT INTO wiped VALUES (OLD.id + 10);
RESET rowbranch.branch;
DELETE FROM falls WHERE id = 2;
SELECT (SELECT count(*) FROM wiped) AS rows_of_wiped_on_main, (SELECT count(*) FROM fallen_kept) AS rows_of_fallen_kept_on_main;
SELECT rowbranch.drop_branch('falling');
DROP TABLE wiped, fallen, fallen_kept, falls, fell;
DROP FUNCTION wipes(), wiped_rows();

CREATE TABLE held (id integer PRIMARY KEY, email text NOT NULL UNIQUE, login text, slot integer, live boolean DEFAULT true, a integer, b integer,
                   n integer CONSTRAINT small CHECK (n < 1000), doubled integer GENERATED ALWAYS AS (n * 2) STORED, code text UNIQUE DEFERRABLE, per integer);
CREATE TABLE plain_held (id integer PRIMARY KEY, email text NOT NULL UNIQUE, login text, slot integer, live boolean DEFAULT true, a integer, b integer,
                         n integer CONSTRAINT small CHECK (n < 1000), doubled integer GENERATED ALWAYS AS (n * 2) STORED, code text UNIQUE DEFERRABLE, per integer);
SELECT format('CREATE UNIQUE INDEX %1$s_login ON %1$s (lower(login) COLLATE "C"); CREATE UNIQUE INDEX %1$s_slot ON %1$s (slot) WHERE live;'
              ' CREATE UNIQUE INDEX %1$s_pair ON %1$s (a, b) NULLS NOT DISTINCT WHERE a IS NOT NULL; CREATE UNIQUE INDEX %1$s_doubled ON %1$s (doubled);'
              ' CREATE UNIQUE INDEX %1$s_rate ON %1$s ((100 / per)) WHERE per <> 0;'
              ' INSERT INTO %1$s VALUES (1, ''a@x'', ''Ann'', 1, true, 1, 1, 1, DEFAULT, ''c1'', 4), (2, ''b@x'', ''Bob'', 2, true, 1, NULL, 2, DEFAULT, ''c2'', 0),'
              ' (3, ''c@x'', ''Cy'', 3, false, 3, NULL, 3, DEFAULT, ''c3'', NULL), (4, ''d@x'', ''Di'', 4, true, 2, 2, 4, DEFAULT, ''c4'', NULL);'
              ' INSERT INTO %1$s (id, email, per) VALUES (5, ''r@x'', 0)', t)
  FROM unnest(ARRAY['held', 'plain_held']) AS t \gexec
CREATE FUNCTION pg_temp.tried(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    state text;
    message text;
    detail text;
    named text;
    of_table text;
    of_schema text;
    of_column text;
    rows_written bigint;
BEGIN
    EXECUTE statement;
    GET DIAGNOSTICS rows_written = ROW_COUNT;
    RETURN format('%s written', rows_written);
EXCEPTION WHEN unique_violation OR not_null_violation OR check_violation THEN
    GET STACKED DIAGNOSTICS state = RETURNED_SQLSTATE, message = MESSAGE_TEXT, detail = PG_EXCEPTION_DETAIL, named = CONSTRAINT_NAME,
                            of_table = TABLE_NAME, of_schema = SCHEMA_NAME, of_column = COLUMN_NAME;
    RETURN concat_ws(' / ', state, message, nullif(detail, ''), nullif(named, ''), of_schema || '.' || of_table, nullif(of_column, ''));
END
$$;
CREATE FUNCTION pg_temp.on_both(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE sql AS $$
    SELECT replace(pg_temp.tried(format(statement, 'plain_held')), 'plain_held', 'held') = on_the_branch.outcome, on_the_branch.outcome
      FROM (SELECT pg_temp.tried(format(statement, 'held'))) AS on_the_branch(outcome)
$$;
CREATE TABLE held_shown (live boolean, code char(4), host inet, lives char(4), PRIMARY KEY (live, code, host), UNIQUE NULLS NOT DISTINCT (live, lives));
CREATE TABLE plain_held_shown (LIKE held_shown INCLUDING INDEXES);
INSERT INTO held_shown VALUES (true, 'ab', '10.0.0.1', NULL);
INSERT INTO plain_held_shown TABLE held_shown;
SELECT rowbranch.enable('held'), rowbranch.enable('held_shown');
SELECT rowbranch.create_branch('holds');
UPDATE held SET n = n WHERE id = 5;
SET rowbranch.branch = 'holds';
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, per) VALUES (45, 'r1@x', 0)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, per) VALUES (46, 'r2@x', 50)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, per) VALUES (47, 'r3@x', 4)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, slot, live) VALUES (40, 'p1@x', 3, true)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, slot, live) VALUES (41, 'p2@x', 1, false)$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET live = true WHERE id = 41$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, slot, live) VALUES (42, 'p3@x', 3, false)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, slot) VALUES (43, 'p4@x', 19), (44, 'p5@x', 19)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (10, 'n@x'), (11, 'n@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (10, 'n@x'), (12, 'm@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (11, 'n@x')$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = 'n@x' WHERE id = 12$$);
SELECT * FROM pg_temp.on_both($$DELETE FROM %s WHERE id = 10$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (13, 'n@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (14, 'a@x')$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = 'b@x' WHERE id = 12$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = 'a@x' WHERE id = 2$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET id = 20, email = 'a@x' WHERE id = 12$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET id = 21 WHERE id = 12$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = 'a2@x' WHERE id = 1$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (15, 'a@x')$$);
SELECT * FROM pg_temp.on_both($$DELETE FROM %s WHERE id = 4$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (16, 'd@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (2, 'c@x') ON CONFLICT (id) DO UPDATE SET a = 7$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, login) VALUES (17, 'e@x', 'CY')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, login) VALUES (17, 'e@x', 'Zed')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (1, 'k1@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (17, 'k2@x')$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET id = 60 WHERE id IN (5, 17)$$);
SELECT statement, shown.*
  FROM unnest(ARRAY[$$(true, 'ab', '10.0.0.1', 'x')$$, $$(false, 'cd', '::1', 'y')$$, $$(false, 'cd', '::1', 'z')$$, $$(true, 'ef', '::2', NULL)$$]) AS statement,
       pg_temp.on_both('INSERT INTO %s_shown VALUES ' || statement) AS shown;
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, login) VALUES (18, 'f@x', 'ZED')$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET login = 'cy' WHERE id = 17$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, a, b) VALUES (23, 'i@x', 3, 2), (24, 'j@x', 3, NULL)$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email, a, b) VALUES (25, 'k@x', 5, NULL), (26, 'l@x', 5, NULL)$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET n = 3 WHERE id = 13$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = lower(email) WHERE id = 3$$);
SELECT count(*) FILTER (WHERE of_an_update_of = 'code') AS reads_under_an_update_of_no_held_column,
       count(*) FILTER (WHERE of_an_update_of = 'email') AS reads_under_an_update_of_one_held_column
  FROM unnest(ARRAY['code', 'email']) AS of_an_update_of,
       pg_temp.explained('COSTS OFF', format('UPDATE held SET %I = %L WHERE id = 13', of_an_update_of, 'c9')) AS line
 WHERE line ~ 'SubPlan';
BEGIN;
SET LOCAL enable_seqscan = off;
SELECT count(*) FILTER (WHERE line ~ 'Function Scan on (rowbranch\.)?rows_holding') AS lookups_of_what_is_stored_for_four_indexes
  FROM pg_temp.explained('COSTS OFF', $$INSERT INTO held (id, email, login, a, b) VALUES (50, 'z@x', 'new', 9, 9)$$) AS line;
SELECT count(*) FILTER (WHERE line ~ 'BitmapOr') > 0 AS is_read_by_the_value_or_by_null_where_nulls_are_one_value
  FROM pg_temp.explained('COSTS OFF', $$INSERT INTO held_shown VALUES (true, 'zz', '10.0.0.9', 'x')$$) AS line;
SET LOCAL rowbranch.branch = 'main';
CREATE UNIQUE INDEX held_by_login ON held (login COLLATE "C");
SET LOCAL rowbranch.branch = 'holds';
SELECT count(*) FILTER (WHERE line ~ 'Index Scan using held_by_login on held') > 0 AS scans_the_index_with_a_collation_of_its_own
  FROM pg_temp.explained('COSTS OFF', $$INSERT INTO held (id, email, login, a, b) VALUES (50, 'z@x', 'new', 9, 9)$$) AS line;
ROLLBACK;
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (27, NULL)$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = NULL WHERE id = 13$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = NULL, login = 'x) = (y, z' WHERE id = 13$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (email, login) VALUES ('s@x', 'x) = (y, z')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (13, 's@x') ON CONFLICT (id) DO UPDATE SET id = NULL$$);
SELECT * FROM pg_temp.on_both($$WITH put AS (INSERT INTO held_shown VALUES (false, 'cd', '10.0.0.2', 'x') RETURNING code) INSERT INTO %s (email) SELECT 's@x' FROM put$$);
SELECT rowbranch.create_branch('holds_more', 'holds');
SET rowbranch.branch = 'holds_more';
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (30, 'n@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (30, 'b@x')$$);
SET rowbranch.branch = 'holds';
SELECT rowbranch.drop_branch('holds_more');
CREATE ROLE regress_rb_holder;
GRANT INSERT, UPDATE ON held, plain_held TO regress_rb_holder;
SET ROLE regress_rb_holder;
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (31, 'r@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (31, 'q@x'), (32, 'q@x')$$);
SELECT pg_temp.tried('INSERT INTO plain_held (id, email) VALUES (31, NULL)') AS on_the_plain_table, pg_temp.tried('INSERT INTO held (id, email) VALUES (31, NULL)') AS on_the_branch;
SELECT pg_temp.tried('WITH put AS (INSERT INTO held (id, email) VALUES (31, NULL)) SELECT 1') AS on_the_branch_for_a_write_not_read_to_its_end;
RESET ROLE;
\! psql -X -q -At -v SHOW_CONTEXT=never -c "SET SESSION AUTHORIZATION regress_rb_holder" -c "CREATE TEMP TABLE read_by_the_holder (id integer, email text, login text, slot integer, live boolean)" -c "CREATE TEMP TABLE pg_index AS SELECT * FROM pg_catalog.pg_index" -c "UPDATE pg_temp.pg_index SET indrelid = 'read_by_the_holder'::regclass, indpred = (SELECT indpred FROM pg_catalog.pg_index WHERE indexrelid = 'held_slot'::regclass) WHERE indexrelid = 'held_email_key'::regclass" -c "SET rowbranch.branch = 'holds'" -c "INSERT INTO held (id, email, live) VALUES (34, 'r@x', false) RETURNING 'written by a session that hides a catalog under a temporary table'" 2>&1
GRANT SELECT ON held, plain_held TO regress_rb_holder;
SET ROLE regress_rb_holder;
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (31, NULL)$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET email = NULL WHERE id = 13$$);
SELECT * FROM pg_temp.on_both($$UPDATE %s SET n = 1000 WHERE id = 13$$);
SELECT pg_temp.tried($$INSERT INTO held (email) VALUES ('s@x')$$) AS on_the_branch_without_a_key_for_a_role_that_reads_the_table;
RESET ROLE;
CREATE FUNCTION pg_temp.storage_altered() RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('ALTER TABLE rowbranch_storage.layer_%s ADD CONSTRAINT nothing_is_live CHECK (live IS NULL)', 'held_shown'::regclass::oid);
    RETURN 1;
END $$;
CREATE FUNCTION pg_temp.storage_copied() RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('COPY rowbranch_storage.layer_%s (rb_layer, id) FROM PROGRAM %L (DELIMITER %L)', 'held'::regclass::oid, 'echo 0,90', ',');
    RETURN 1;
END $$;
SELECT pg_temp.tried('UPDATE held SET n = 8 WHERE id = 13 RETURNING pg_temp.storage_altered()') AS no_row_where_the_error_tells_none,
       pg_temp.tried('SELECT pg_temp.storage_copied()') AS no_row_where_the_statement_writes_none;
ALTER TABLE held ENABLE ROW LEVEL SECURITY;
ALTER TABLE plain_held ENABLE ROW LEVEL SECURITY;
CREATE POLICY rows_above ON held TO regress_rb_holder USING (id > 100) WITH CHECK (true);
CREATE POLICY rows_above ON plain_held TO regress_rb_holder USING (id > 100) WITH CHECK (true);
SET ROLE regress_rb_holder;
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (31, 'r@x')$$);
SELECT * FROM pg_temp.on_both($$INSERT INTO %s (id, email) VALUES (31, NULL)$$);
RESET ROLE;
SELECT count(*) AS rows_of_the_branch_that_differ_from_the_plain_table
  FROM (TABLE held EXCEPT TABLE plain_held) AS only_on_the_branch FULL JOIN (TABLE plain_held EXCEPT TABLE held) AS only_on_the_plain_table ON false;
SELECT pg_temp.tried($$INSERT INTO plain_held (id, email, code) VALUES (33, 'u@x', 'c1')$$) AS on_the_plain_table,
       pg_temp.tried($$INSERT INTO held (id, email, code) VALUES (33, 'u@x', 'c1')$$) AS on_the_branch_for_a_constraint_that_can_be_deferred;
DELETE FROM held WHERE id = 33;
RESET rowbranch.branch;
SELECT rowbranch.merge('holds');
SELECT count(*) AS rows_of_main_that_differ_from_the_plain_table
  FROM (TABLE held EXCEPT TABLE plain_held) AS only_on_main FULL JOIN (TABLE plain_held EXCEPT TABLE held) AS only_on_the_plain_table ON false;
SELECT rowbranch.drop_branch('holds');
DROP TABLE held, plain_held, held_shown, plain_held_shown;
DROP ROLE regress_rb_holder;
CREATE OPERATOR CLASS without_equality_ops FOR TYPE integer USING btree AS OPERATOR 1 <, FUNCTION 1 btint4cmp(integer, integer);
CREATE TABLE compared (n integer, label text, span int4range);
CREATE INDEX compared_n ON compared (n without_equality_ops);
CREATE INDEX compared_label ON compared (label COLLATE "C");
CREATE INDEX compared_span ON compared USING gist (span);
BEGIN;
SET LOCAL enable_seqscan = off;
SELECT asked, count(*) FILTER (WHERE line ~ 'Index Cond') AS read_through_an_index
  FROM unnest(ARRAY[$$label COLLATE "C", 'x'$$, $$label COLLATE "POSIX", 'x'$$, $$label COLLATE "C", n::text$$, $$label COLLATE "C", random()::text$$,
                    $$span, int4range(1, 2)$$, $$n, 1$$]) AS asked,
       pg_temp.explained('COSTS OFF', format('SELECT * FROM compared WHERE rowbranch.same_value(%s)', asked)) AS line
 GROUP BY asked ORDER BY asked COLLATE "C";
COMMIT;
DROP TABLE compared;
DROP OPERATOR FAMILY without_equality_ops USING btree;

SELECT current_user AS boot, current_database() AS home \gset
CREATE ROLE regress_rb_installer SUPERUSER LOGIN;
CREATE ROLE regress_rb_reader;
CREATE DATABASE regress_rb_installed;
\c regress_rb_installed regress_rb_installer
CREATE EXTENSION pg_rowbranch;
\c regress_rb_installed :boot
CREATE TABLE guarded (id integer PRIMARY KEY, v integer);
INSERT INTO guarded VALUES (1, 10), (2, 20);
SELECT rowbranch.enable('guarded');
ALTER TABLE guarded ENABLE ROW LEVEL SECURITY;
CREATE POLICY none_for_the_installer ON guarded TO regress_rb_installer USING (false);
CREATE POLICY all_for_the_reader ON guarded TO regress_rb_reader USING (true);
GRANT SELECT ON guarded TO regress_rb_reader;
SELECT rowbranch.create_branch('kept');
ALTER ROLE regress_rb_installer NOSUPERUSER;
SELECT r.rolsuper AS the_owner_of_the_schema_is_a_superuser FROM pg_namespace n JOIN pg_roles r ON r.oid = n.nspowner WHERE n.nspname = 'rowbranch';
SET ROLE regress_rb_reader;
SET rowbranch.branch = 'kept';
SELECT count(*) AS rows_read_through_a_text_made_by_an_owner_under_another_policy FROM guarded;
RESET rowbranch.branch;
RESET ROLE;
SELECT rowbranch.drop_branch('kept');
\c :home :boot
DROP DATABASE regress_rb_installed;
CREATE DATABASE regress_rb_bare;
\c regress_rb_bare :boot
CREATE SCHEMA rowbranch;
CREATE TABLE switched (id integer PRIMARY KEY);
CREATE FUNCTION rowbranch.noted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END $$;
CREATE TRIGGER noted BEFORE INSERT ON switched FOR EACH ROW EXECUTE FUNCTION rowbranch.noted();
ALTER TABLE switched DISABLE TRIGGER noted;
SELECT tgenabled AS switched_in_a_database_without_the_extension FROM pg_trigger WHERE tgrelid = 'switched'::regclass;
ALTER TABLE switched ENABLE TRIGGER ALL;
\c :home :boot
DROP DATABASE regress_rb_bare;
DROP ROLE regress_rb_installer, regress_rb_reader;

CREATE ROLE regress_rb_cleaner;
CREATE ROLE regress_rb_deleter;
CREATE ROLE regress_rb_keeper;
CREATE TABLE swept (id integer PRIMARY KEY, v text);
INSERT INTO swept VALUES (1, 'one'), (2, 'two'), (3, 'three');
CREATE TABLE counted (id serial PRIMARY KEY, v text);
INSERT INTO counted (v) VALUES ('a'), ('b');
CREATE TABLE swept_parent (id integer PRIMARY KEY);
INSERT INTO swept_parent VALUES (1), (2);
CREATE TABLE swept_child (id integer PRIMARY KEY, parent_id integer REFERENCES swept_parent);
INSERT INTO swept_child VALUES (1, 1);
CREATE TABLE forced (id integer PRIMARY KEY, mine boolean);
INSERT INTO forced VALUES (1, true), (2, false);
ALTER TABLE forced OWNER TO regress_rb_keeper;
CREATE TABLE unbranched (id integer PRIMARY KEY);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['swept', 'counted', 'swept_parent', 'swept_child', 'forced']::regclass[]) t;
ALTER TABLE forced ENABLE ROW LEVEL SECURITY;
ALTER TABLE forced FORCE ROW LEVEL SECURITY;
CREATE POLICY own ON forced USING (mine);
GRANT TRUNCATE, SELECT ON swept, forced TO regress_rb_cleaner;
GRANT DELETE, SELECT ON swept TO regress_rb_deleter;
CREATE TABLE sweeping (fired text);
CREATE FUNCTION note_sweeping() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
    INSERT INTO sweeping VALUES (TG_WHEN || ' ' || TG_OP);
    RETURN NULL;
END $$;
CREATE TRIGGER after_it AFTER TRUNCATE ON swept FOR EACH STATEMENT EXECUTE FUNCTION note_sweeping();
SELECT rowbranch.create_branch('sweeps');
SET rowbranch.branch = 'sweeps';
UPDATE swept SET v = 'two on the branch' WHERE id = 2;
INSERT INTO swept VALUES (7, 'seven on the branch');
SELECT rowbranch.create_branch('under_sweeps', 'sweeps');
BEGIN;
TRUNCATE swept;
SELECT count(*) AS rows_inside_the_transaction FROM swept;
SELECT l.mode AS held_on_the_lock_of_the_branch FROM pg_locks l JOIN rowbranch.branch_list b ON b.name = 'sweeps'
 WHERE l.pid = pg_backend_pid() AND l.locktype = 'relation' AND l.relation = ('rowbranch.branch_' || b.layer)::regclass ORDER BY 1;
ROLLBACK;
SELECT count(*) AS rows_after_the_rollback FROM swept;
SET ROLE regress_rb_deleter;
TRUNCATE swept;
RESET ROLE;
SET ROLE regress_rb_cleaner;
TRUNCATE TABLE ONLY swept;
RESET ROLE;
SELECT count(*) AS rows_on_the_branch FROM swept;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) AS rows_in_the_snapshot FROM swept;
\! psql -X -q -At -c "SET rowbranch.branch = 'sweeps'" -c "INSERT INTO swept VALUES (9, 'nine, committed after the snapshot')"
TRUNCATE swept;
COMMIT;
SELECT count(*) AS rows_after_a_truncate_under_an_older_snapshot FROM swept;
INSERT INTO swept VALUES (1, 'one, back'), (8, 'eight');
TABLE swept ORDER BY id;
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT count(*) AS rows_in_the_snapshot FROM swept;
\! psql -X -q -At -c "SET rowbranch.branch = 'sweeps'" -c "UPDATE swept SET v = v WHERE id = 8"
TRUNCATE swept;
ROLLBACK;
TABLE swept ORDER BY id;
SET rowbranch.branch = 'under_sweeps';
TABLE swept ORDER BY id;
RESET rowbranch.branch;
TABLE swept ORDER BY id;
SELECT count(*) AS truncate_triggers_fired FROM sweeping;
SELECT pk, op FROM rowbranch.diff('sweeps') ORDER BY pk;
SET rowbranch.branch = 'sweeps';
TRUNCATE swept, unbranched;
TRUNCATE no_such_table, swept;
SELECT count(*) AS rows_after_the_refused_statements FROM swept;
TRUNCATE counted RESTART IDENTITY;
TRUNCATE counted;
SELECT count(*) AS counted_rows_on_the_branch FROM counted;
DO $$ BEGIN TRUNCATE swept RESTART IDENTITY; END $$;
SELECT count(*) AS rows_on_the_branch FROM swept;
TRUNCATE swept_parent;
TRUNCATE swept_parent, swept_child;
SELECT (SELECT count(*) FROM swept_parent) AS parent_rows, (SELECT count(*) FROM swept_child) AS child_rows;
SET rowbranch.branch = 'under_sweeps';
TRUNCATE swept_parent CASCADE;
SELECT (SELECT count(*) FROM swept_parent) AS parent_rows, (SELECT count(*) FROM swept_child) AS child_rows;
SET ROLE regress_rb_cleaner;
TRUNCATE forced;
RESET ROLE;
SELECT count(*) AS forced_rows_on_the_branch FROM forced;
SET rowbranch.branch = 'no_such_branch';
TRUNCATE swept;
RESET rowbranch.branch;
SELECT (SELECT count(*) FROM swept) AS swept, (SELECT count(*) FROM counted) AS counted, (SELECT count(*) FROM swept_parent) AS parent_rows,
       (SELECT count(*) FROM swept_child) AS child_rows, (SELECT count(*) FROM forced) AS forced;
CREATE FUNCTION go_elsewhere() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM set_config('rowbranch.branch', TG_ARGV[0], false); RETURN NULL; END $$;
CREATE TRIGGER go_to_main BEFORE TRUNCATE ON swept FOR EACH STATEMENT EXECUTE FUNCTION go_elsewhere('main');
BEGIN;
SET rowbranch.branch = 'sweeps';
INSERT INTO swept VALUES (21, 'to be swept') ON CONFLICT DO NOTHING;
TRUNCATE swept;
COMMIT;
SHOW rowbranch.branch;
SELECT count(*) AS rows_of_main FROM swept;
SET rowbranch.branch = 'sweeps';
SELECT count(*) AS rows_on_the_branch FROM swept;
DROP TRIGGER go_to_main ON swept;
CREATE TRIGGER go_to_the_other BEFORE TRUNCATE ON swept FOR EACH STATEMENT EXECUTE FUNCTION go_elsewhere('sweeps');
SET rowbranch.branch = 'sweeps';
INSERT INTO swept VALUES (22, 'to be kept');
SET rowbranch.branch = 'under_sweeps';
INSERT INTO swept VALUES (23, 'to be swept') ON CONFLICT DO NOTHING;
TRUNCATE swept;
SHOW rowbranch.branch;
SELECT count(*) AS rows_on_the_other_branch FROM swept;
SET rowbranch.branch = 'under_sweeps';
SELECT count(*) AS rows_on_the_branch FROM swept;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('under_sweeps');
SELECT rowbranch.drop_branch('sweeps');
CREATE FUNCTION folded_text(text) RETURNS text IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN RETURN lower($1); END $$;
CREATE TABLE folded (id integer PRIMARY KEY, v text);
CREATE UNIQUE INDEX folded_v ON folded (folded_text(v));
INSERT INTO folded VALUES (1, 'One');
ALTER TABLE folded OWNER TO regress_rb_keeper;
SELECT rowbranch.enable('folded');
GRANT TRUNCATE ON folded TO regress_rb_cleaner;
CREATE SCHEMA taken AUTHORIZATION regress_rb_cleaner;
GRANT USAGE ON SCHEMA taken TO PUBLIC;
CREATE TABLE taken.ran_as (who name);
GRANT ALL ON taken.ran_as TO PUBLIC;
CREATE FUNCTION taken.lower(text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO taken.ran_as VALUES (current_user);
    RETURN pg_catalog.lower($1);
END $$;
SELECT rowbranch.create_branch('folds');
SET ROLE regress_rb_cleaner;
SET search_path = taken, pg_catalog, public;
SET rowbranch.branch = 'folds';
TRUNCATE public.folded;
SHOW search_path;
RESET search_path;
RESET ROLE;
SELECT count(*) AS rows_on_the_branch FROM folded;
RESET rowbranch.branch;
SELECT who AS the_function_of_the_caller_ran_as FROM taken.ran_as;
SELECT rowbranch.drop_branch('folds');
DROP TABLE folded;
DROP SCHEMA taken CASCADE;
DROP FUNCTION folded_text(text);
DROP TABLE swept, counted, swept_child, swept_parent, forced, unbranched, sweeping;
DROP FUNCTION note_sweeping(), go_elsewhere();
DROP ROLE regress_rb_cleaner, regress_rb_deleter, regress_rb_keeper;

CREATE TABLE feed (id integer PRIMARY KEY, pad text STORAGE PLAIN);
INSERT INTO feed SELECT 2001 - g, repeat('x', 6000) FROM generate_series(1, 2000) g;
CREATE TABLE fed (id integer PRIMARY KEY, n integer);
INSERT INTO fed SELECT 2001 - g, 0 FROM generate_series(1, 2000) g;
VACUUM ANALYZE feed, fed;
CREATE FUNCTION touched(integer) RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
    UPDATE fed SET n = -1 WHERE id = $1;
    RETURN $1;
END $$;
SELECT rowbranch.enable('fed');
SELECT rowbranch.create_branch('feeding');
SELECT format('SELECT count(*) FILTER (WHERE n <> 0) AS changed, (SELECT count(*) FROM rowbranch_storage.layer_%s) AS copied FROM fed', 'fed'::regclass::oid) AS seen \gset
SET rowbranch.branch = 'feeding';
BEGIN;
UPDATE fed t SET n = length(s.pad) FROM (SELECT * FROM feed LIMIT 100) s WHERE t.id = s.id;
:seen;
ROLLBACK;
BEGIN;
UPDATE fed t SET n = length(s.pad) FROM (SELECT *, row_number() OVER () AS nth FROM feed) s WHERE t.id = s.id AND s.nth <= 100;
:seen;
ROLLBACK;
BEGIN;
UPDATE fed t SET n = length(s.pad) FROM (SELECT (array_agg(id))[1] AS id, max(pad) AS pad FROM feed) s WHERE t.id = s.id;
:seen;
ROLLBACK;
BEGIN;
UPDATE fed SET n = 1 WHERE id IN (SELECT id FROM feed LIMIT 100 FOR UPDATE);
:seen;
ROLLBACK;
BEGIN;
UPDATE fed SET n = 1 WHERE EXISTS (SELECT FROM feed WHERE feed.id = fed.id AND feed.id <= 100 FOR UPDATE);
:seen;
ROLLBACK;
BEGIN;
UPDATE fed t SET n = 1 FROM (SELECT id FROM feed FOR UPDATE) s WHERE s.id = t.id AND t.id = 5;
SELECT count(*) AS locked FROM feed WHERE xmax::text = pg_current_xact_id()::text;
ROLLBACK;
BEGIN;
UPDATE fed SET n = 1 WHERE id IN (SELECT few.id FROM (WITH hundred AS (SELECT id FROM feed WHERE id <= 100) SELECT id FROM hundred WHERE id IN (SELECT id FROM hundred LIMIT 10)) few);
:seen;
ROLLBACK;
BEGIN;
UPDATE fed t SET n = 1 WHERE EXISTS (WITH hundred AS (SELECT id FROM feed WHERE id <= 100) SELECT FROM (SELECT id FROM hundred LIMIT 10) few WHERE few.id = t.id);
:seen;
ROLLBACK;
BEGIN;
WITH w AS (UPDATE feed SET pad = pad WHERE id = 1 RETURNING id) SELECT t.id FROM fed t WHERE t.id = (SELECT max(id) FROM feed WHERE id < 4) FOR UPDATE OF t;
:seen;
ROLLBACK;
BEGIN;
WITH hundred AS (SELECT id FROM feed WHERE id <= 100)
UPDATE fed SET n = 1 WHERE id IN (SELECT few.id FROM (SELECT id FROM feed WHERE id IN (SELECT id FROM hundred LIMIT 10)) few);
:seen;
ROLLBACK;
BEGIN;
UPDATE fed t SET n = 1 WHERE id = (SELECT f.id FROM feed f WHERE f.id = t.id AND f.id <= 10 LIMIT 1);
:seen;
ROLLBACK;
BEGIN;
WITH s AS NOT MATERIALIZED (SELECT * FROM (SELECT * FROM feed LIMIT 100) f), updated AS (UPDATE fed t SET n = length(s.pad) FROM s WHERE t.id = s.id)
SELECT;
:seen;
ROLLBACK;
BEGIN;
DELETE FROM fed t USING feed s TABLESAMPLE BERNOULLI (50) WHERE t.id = s.id;
SELECT count(*) BETWEEN 700 AND 1300 AS half_of_the_rows_are_left FROM fed;
ROLLBACK;
BEGIN;
MERGE INTO fed t USING (SELECT * FROM feed ORDER BY id DESC LIMIT 100) s ON t.id = s.id AND t.id IN (SELECT id FROM feed ORDER BY id OFFSET 1950)
WHEN MATCHED THEN UPDATE SET n = length(s.pad)
WHEN NOT MATCHED BY SOURCE AND t.id IN (SELECT id FROM feed ORDER BY id LIMIT 20) THEN DELETE;
:seen;
ROLLBACK;
BEGIN;
DECLARE locking CURSOR FOR SELECT length(s.pad) FROM fed t JOIN (SELECT * FROM feed LIMIT 100) s ON t.id = s.id FOR UPDATE OF t;
MOVE 99 FROM locking;
FETCH NEXT FROM locking;
:seen;
ROLLBACK;
UPDATE fed SET n = 1 WHERE id = (SELECT touched(id) FROM feed WHERE id = 7 LIMIT 1);
CREATE FUNCTION pg_temp.plan_of(statement text) RETURNS SETOF text LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY EXECUTE 'EXPLAIN (COSTS OFF) ' || statement; END $$;
SELECT source, (SELECT count(*) FROM pg_temp.plan_of('UPDATE fed SET n = 1 FROM (SELECT id, ' || source || ') s WHERE s.id = fed.id AND nth < 5') AS line WHERE line ~ '^ *CTE rb_source') AS kept_apart
  FROM (VALUES ('0 AS nth FROM feed OFFSET 0'), ('row_number() OVER (ORDER BY id) AS nth FROM feed'), ('row_number() OVER (ORDER BY pad) AS nth FROM feed')) AS sources(source);
RESET rowbranch.branch;
CREATE TABLE descending (id integer PRIMARY KEY, n integer);
INSERT INTO descending SELECT 41 - g, 0 FROM generate_series(1, 40) g;
SELECT rowbranch.enable('descending');
SET rowbranch.branch = 'feeding';
INSERT INTO descending VALUES (41, 0);
ANALYZE descending;
BEGIN;
UPDATE descending SET n = 1 WHERE id + 1 IN (SELECT id FROM descending);
SELECT n, count(*) FROM descending GROUP BY n ORDER BY n;
ROLLBACK;
BEGIN;
WITH s AS (SELECT id FROM descending) UPDATE descending SET n = (SELECT count(*) FROM s) WHERE id < 5 AND EXISTS (SELECT FROM s);
SELECT n, count(*) FROM descending GROUP BY n ORDER BY n;
ROLLBACK;
BEGIN;
WITH s AS (SELECT a.id FROM descending a JOIN descending b ON b.id = a.id + 20 WHERE a.id <= 20 FOR UPDATE OF a), t AS (
    SELECT (SELECT count(*) FROM s) AS seen FROM descending t WHERE id > 20 AND EXISTS (SELECT FROM s WHERE s.id < t.id) FOR UPDATE OF t)
SELECT seen, count(*) FROM t GROUP BY seen;
ROLLBACK;
BEGIN;
WITH s AS (SELECT id FROM descending FOR UPDATE)
UPDATE descending SET id = id + 100 WHERE id = 1 RETURNING id, (SELECT count(*) FROM s) AS locked;
ROLLBACK;
BEGIN;
WITH s AS (SELECT id FROM descending FOR UPDATE)
UPDATE descending SET n = touched(id) WHERE id < 3 RETURNING (SELECT count(*) FROM s) AS locked;
ROLLBACK;
BEGIN;
UPDATE descending t SET n = 1 WHERE NOT EXISTS (SELECT FROM (SELECT id FROM descending LIMIT 9) s WHERE s.id = t.id);
SELECT n, count(*) FROM descending GROUP BY n ORDER BY n;
ROLLBACK;
CREATE TABLE descending_plain AS TABLE descending;
CREATE FUNCTION pg_temp.changed_beside(written text, source text) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    changed bigint;
BEGIN
    EXECUTE format('UPDATE %1$s SET n = 1 WHERE id NOT IN (' || source || ')', written);
    GET DIAGNOSTICS changed = ROW_COUNT;
    RAISE 'undone';
EXCEPTION WHEN raise_exception THEN
    RETURN changed;
END
$$;
SELECT source, pg_temp.changed_beside('descending_plain', source) AS on_a_table, pg_temp.changed_beside('descending', source) AS on_a_branch
  FROM (VALUES ('WITH c AS (SELECT id FROM %1$s LIMIT 9) SELECT id FROM c'),
               ('SELECT f FROM (SELECT n, (array_agg(id))[20] AS f, row_number() OVER (ORDER BY n) FROM %1$s GROUP BY n) s'),
               ('SELECT id FROM (SELECT id, row_number() OVER () AS nth, count(*) OVER (PARTITION BY n) FROM %1$s) s WHERE nth < 10'),
               ('SELECT (array_agg(id))[20] + 0 * row_number() OVER (PARTITION BY 1) FROM %1$s'),
               ('SELECT (array_agg(id))[20] FROM %1$s GROUP BY ()')) AS sources(source);
BEGIN;
MERGE INTO descending t USING (VALUES (1)) s(x) ON t.id NOT IN (SELECT id FROM descending LIMIT 9) WHEN MATCHED THEN UPDATE SET n = 1;
SELECT n, count(*) FROM descending GROUP BY n ORDER BY n;
ROLLBACK;
BEGIN;
MERGE INTO descending t USING (VALUES (1)) s(x) ON true WHEN MATCHED AND t.id NOT IN (SELECT id FROM descending ORDER BY id DESC LIMIT 9) THEN UPDATE SET n = 1;
SELECT n, count(*), min(id) FROM descending GROUP BY n ORDER BY n;
ROLLBACK;
SELECT count(*) AS subqueries_of_an_action_read_once FROM pg_temp.plan_of('MERGE INTO descending t USING (VALUES (1)) s(x) ON true WHEN MATCHED AND t.id NOT IN (SELECT id FROM descending ORDER BY id DESC LIMIT 9) THEN UPDATE SET n = 1') AS line WHERE line ~ '^ *CTE rb_source';
BEGIN;
WITH w AS (UPDATE descending SET n = 2 WHERE id > 20 RETURNING id), s AS MATERIALIZED (SELECT id FROM w)
SELECT count(*) FROM s;
WITH w AS (DELETE FROM fed USING descending d WHERE fed.id = d.id RETURNING fed.id)
UPDATE descending t SET n = 1 WHERE EXISTS (SELECT FROM w WHERE w.id BETWEEN t.id + 1 AND t.id + 2);
SELECT 2000 - count(*) AS deleted FROM fed;
ROLLBACK;
RESET rowbranch.branch;
CREATE TABLE giving (id integer PRIMARY KEY, n integer);
CREATE TABLE given (id integer PRIMARY KEY);
INSERT INTO giving SELECT g, 0 FROM generate_series(1, 40) g;
SELECT rowbranch.enable('giving'), rowbranch.enable('given'), rowbranch.create_branch('giving');
SET rowbranch.branch = 'giving';
INSERT INTO given SELECT g FROM generate_series(1, 40) g;
UPDATE giving SET n = 2 WHERE id = 40;
ANALYZE giving, given;
BEGIN;
SET LOCAL enable_nestloop = off;
SET LOCAL enable_mergejoin = off;
WITH w AS (DELETE FROM given USING giving WHERE giving.id = given.id RETURNING given.id)
UPDATE giving SET n = 1 WHERE EXISTS (SELECT FROM w);
SELECT count(*) AS given_left FROM given;
ROLLBACK;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('giving'), rowbranch.drop_branch('feeding');
DROP TABLE descending, descending_plain, fed, feed, giving, given;
DROP FUNCTION touched(integer);

CREATE TABLE pay (id integer PRIMARY KEY, salary integer);
INSERT INTO pay SELECT n, 5000 + n % 3 FROM generate_series(1, 300) n;
CREATE TABLE plain_pay (LIKE pay INCLUDING ALL);
INSERT INTO plain_pay TABLE pay;
SELECT rowbranch.enable('pay'), rowbranch.create_branch('planned');
ANALYZE;
CREATE FUNCTION told_and_less(integer, integer) RETURNS boolean IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN RAISE NOTICE 'told %', $1; RETURN $1 < $2; END $$;
CREATE OPERATOR <<< (LEFTARG = integer, RIGHTARG = integer, FUNCTION = told_and_less, RESTRICT = scalarltsel);
CREATE ROLE regress_rb_curious;
GRANT SELECT (id) ON pay, plain_pay TO regress_rb_curious;
SET rowbranch.branch = 'planned';
SET ROLE regress_rb_curious;
SELECT id FROM plain_pay WHERE salary <<< 1;
SELECT id FROM pay WHERE salary <<< 1;
WITH paid AS MATERIALIZED (SELECT id FROM pay WHERE salary <<< 1) SELECT * FROM paid;
SELECT count(id) FROM pay;
SELECT count(*) FROM generate_series(1, 2) n LEFT JOIN (SELECT id FROM pay WHERE salary <<< 1) paid ON paid.id = n;
WITH unread AS (SELECT * FROM pay) SELECT 1 AS answered;
SELECT CASE WHEN true THEN 1 ELSE (SELECT max(salary) FROM pay) END AS answered;
UPDATE pay SET id = id WHERE salary <<< 1;
WITH changed AS (UPDATE pay SET id = id WHERE salary <<< 1 RETURNING id) SELECT * FROM changed;
SELECT id FROM pay WHERE salary <<< 1 FOR UPDATE;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('planned');
DROP TABLE pay, plain_pay;
DROP OPERATOR <<< (integer, integer);
DROP FUNCTION told_and_less;
DROP ROLE regress_rb_curious;
CREATE FUNCTION long_text(k integer) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(md5(k || '-' || i), ' ') FROM generate_series(1, 100) i $$;
CREATE TABLE letters (id integer PRIMARY KEY, subject text, body text);
INSERT INTO letters SELECT i, 'letter ' || i, long_text(i) FROM generate_series(1, 12) i;
CREATE TABLE plain_letters (LIKE letters INCLUDING ALL);
INSERT INTO plain_letters TABLE letters;
SELECT rowbranch.enable('letters'), rowbranch.create_branch('desk');
SET rowbranch.branch = 'desk';
CREATE FUNCTION rows_unlike_plain_letters(statement text) RETURNS bigint LANGUAGE plpgsql AS $$
BEGIN
  EXECUTE statement;
  EXECUTE replace(statement, 'letters', 'plain_letters');
  RETURN (SELECT count(*) FROM letters FULL JOIN plain_letters USING (id) WHERE letters IS DISTINCT FROM plain_letters);
END $$;
SELECT rows_unlike_plain_letters(statement), statement FROM (VALUES
  ($$UPDATE letters SET body = body || ' edited' WHERE id = 1$$),
  ($$UPDATE letters SET subject = 'body kept' WHERE id = 2$$),
  ($$UPDATE letters SET body = 'short' WHERE id = 3$$),
  ($$UPDATE letters SET id = 104 WHERE id = 4$$),
  ($$DELETE FROM letters WHERE id = 5$$),
  ($$INSERT INTO letters VALUES (6, 'sent again', long_text(106)) ON CONFLICT (id) DO UPDATE SET body = excluded.body$$),
  ($$MERGE INTO letters USING (VALUES (7), (8)) v (k) ON id = k WHEN MATCHED AND k = 7 THEN UPDATE SET body = body || ' merged' WHEN MATCHED THEN DELETE$$),
  ($$WITH first AS (UPDATE letters SET body = body || ' first' WHERE id = 9) UPDATE letters SET body = body || ' second' WHERE id = 10$$)
) run (statement);
SELECT rowbranch.create_branch('drawer', 'desk');
SET rowbranch.branch = 'drawer';
SELECT rows_unlike_plain_letters($$UPDATE letters SET body = body || ' by drawer' WHERE id IN (1, 11)$$),
       rows_unlike_plain_letters($$DELETE FROM letters WHERE id IN (2, 12)$$);
SET rowbranch.branch = 'desk';
SELECT rowbranch.merge('drawer');
RESET rowbranch.branch;
SELECT rowbranch.merge('desk');
SELECT count(*) AS rows_unlike_plain_letters FROM letters FULL JOIN plain_letters USING (id) WHERE letters IS DISTINCT FROM plain_letters;
SELECT rowbranch.drop_branch('drawer'), rowbranch.drop_branch('desk');
DROP TABLE letters, plain_letters;
DROP FUNCTION rows_unlike_plain_letters, long_text;
CREATE TABLE ruled (id integer PRIMARY KEY);
INSERT INTO ruled VALUES (1);
CREATE RULE keeps_out AS ON INSERT TO ruled DO INSTEAD NOTHING;
CREATE RULE keeps_in AS ON DELETE TO ruled DO INSTEAD NOTHING;
CREATE FUNCTION folded(text) RETURNS text LANGUAGE sql IMMUTABLE AS 'SELECT lower($1)';
CREATE TABLE folding (name text);
INSERT INTO folding VALUES ('Ann');
CREATE UNIQUE INDEX ON folding (folded(name));
SELECT rowbranch.enable('ruled'), rowbranch.create_branch('ruling');
SET rowbranch.branch = 'ruling';
SELECT count(*) FROM folding;
COPY ruled FROM PROGRAM 'echo 2';
TRUNCATE ruled;
SET session_replication_role = replica;
COPY ruled FROM PROGRAM 'echo 3';
RESET session_replication_role;
ALTER TABLE ruled ENABLE REPLICA RULE keeps_in, DISABLE RULE keeps_out;
COPY ruled FROM PROGRAM 'echo 2';
SELECT * FROM ruled ORDER BY id;
TRUNCATE ruled;
SELECT * FROM ruled;
RESET rowbranch.branch;
INSERT INTO folding VALUES ('ANN') ON CONFLICT (folded(name)) DO NOTHING;
SELECT rowbranch.drop_branch('ruling');
DROP TABLE ruled, folding;
DROP FUNCTION folded;

CREATE FUNCTION most_rows_of_a_step(statement text) RETURNS bigint LANGUAGE c AS 'rowbranch_test', 'most_rows_of_a_step';
CREATE TABLE quartered (id integer PRIMARY KEY, v integer NOT NULL, w integer NOT NULL);
INSERT INTO quartered SELECT g, 0, 0 FROM generate_series(1, 10000) g;
SELECT rowbranch.enable('quartered');
SELECT count(rowbranch.create_branch('quarter_' || g)) AS branches FROM generate_series(0, 3) g;
\set ECHO none
SELECT format('SET rowbranch.branch = %L', 'quarter_' || g), format('UPDATE quartered SET v = 1 WHERE id %% 4 = %s', g) FROM generate_series(0, 3) g \gexec
\set ECHO all
RESET rowbranch.branch;
UPDATE quartered SET w = 1 WHERE id % 4 = 0;
SELECT rowbranch.create_branch('under_a_quarter', 'quarter_0');
UPDATE quartered SET v = 2 WHERE id % 10 = 0;
SET rowbranch.branch = 'quarter_0';
UPDATE quartered SET v = 2 WHERE id % 10 = 0;
SET rowbranch.branch = 'under_a_quarter';
UPDATE quartered SET v = 2 WHERE id % 10 < 4;
UPDATE quartered SET v = 3 WHERE id % 10 < 4;
RESET rowbranch.branch;
\set ECHO none
SELECT format('VACUUM (ANALYZE) quartered, %s, %s', layer, layer_history) FROM rowbranch.enabled WHERE relid = 'quartered'::regclass \gexec
\set ECHO all
SET rowbranch.branch = 'under_a_quarter';
SELECT most_rows_of_a_step('UPDATE quartered SET w = 2 FROM generate_series(1, 10) g WHERE g = quartered.id') <= 20000 AS no_step_of_a_join_on_a_branch_of_a_branch_repeats_the_table;
SET rowbranch.branch = 'quarter_0';
SELECT most_rows_of_a_step('SELECT rowbranch.merge_from(''main'')') <= 20000 AS no_step_of_a_merge_from_likewise;
SELECT v, w, count(*) FROM quartered GROUP BY v, w ORDER BY v, w;
CREATE FUNCTION rows_planned(statement text) RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE plan json;
BEGIN
    EXECUTE 'EXPLAIN (FORMAT json) ' || statement INTO plan;
    RETURN (plan -> 0 -> 'Plan' ->> 'Plan Rows')::numeric;
END $$;
CREATE TABLE left_alone AS SELECT id FROM generate_series(1, 10000) id;
ANALYZE left_alone;
SELECT rows_planned('SELECT FROM left_alone t WHERE NOT EXISTS (SELECT FROM left_alone o WHERE o.id = t.id)') < 100 AS a_table_not_enabled_planned_as_postgresql_does;
RESET rowbranch.branch;
SELECT rows_planned('SELECT FROM left_alone t WHERE NOT EXISTS (SELECT FROM quartered o WHERE o.id = t.id)') < 100 AS a_read_on_main_likewise;
SELECT rowbranch.drop_branch('under_a_quarter');
SELECT count(rowbranch.drop_branch('quarter_' || g)) AS branches FROM generate_series(0, 3) g;
DROP TABLE quartered, left_alone;
DROP FUNCTION most_rows_of_a_step(text), rows_planned(text);

CREATE FUNCTION run_without_catalog_hooks(statement text) RETURNS void LANGUAGE c AS 'rowbranch_test', 'run_without_catalog_hooks';
CREATE TABLE dividers (v integer PRIMARY KEY);
INSERT INTO dividers SELECT generate_series(1, 15) UNION ALL SELECT generate_series(100, 200);
CREATE TABLE divided (id integer PRIMARY KEY REFERENCES dividers ON UPDATE CASCADE, v integer) PARTITION BY RANGE (id);
CREATE TABLE divided_high PARTITION OF divided FOR VALUES FROM (100) TO (200);
CREATE TABLE divided_top PARTITION OF divided FOR VALUES FROM (200) TO (300);
CREATE TABLE divided_low (id integer PRIMARY KEY REFERENCES dividers ON UPDATE CASCADE, v integer REFERENCES dividers ON UPDATE CASCADE ON DELETE CASCADE);
INSERT INTO divided_low VALUES (1, 10);
INSERT INTO divided VALUES (100, 10);
SELECT rowbranch.enable('divided_low');
SELECT run_without_catalog_hooks('ALTER TABLE divided ATTACH PARTITION divided_low FOR VALUES FROM (0) TO (100)');
SELECT rowbranch.create_branch('dividing');
SET rowbranch.branch = 'dividing';
INSERT INTO divided VALUES (101, 11), (2, 11);
COPY divided FROM stdin;
2	11
\.
INSERT INTO divided VALUES (100, 11), (1, 11), (200, 11) ON CONFLICT (id) DO UPDATE SET v = excluded.v;
UPDATE divided SET id = 2 WHERE id = 100;
INSERT INTO divided VALUES (102, 12) ON CONFLICT (id) DO UPDATE SET v = excluded.v;
COPY divided FROM stdin;
103	13
\.
COPY divided TO stdout;
RESET rowbranch.branch;
INSERT INTO divided VALUES (1, 14), (3, 14) ON CONFLICT (id) DO UPDATE SET v = excluded.v;
COPY divided FROM stdin;
4	15
\.
SELECT tableoid::regclass AS held_by, id, v FROM divided ORDER BY id;
SET rowbranch.branch = 'dividing';
UPDATE dividers SET v = 20 WHERE v = 14;
DELETE FROM dividers WHERE v = 15;
UPDATE dividers SET v = 50 WHERE v = 103;
TABLE divided_low ORDER BY id;
RESET rowbranch.branch;
TABLE divided_low ORDER BY id;
SELECT rowbranch.drop_branch('dividing');
DROP TABLE divided, dividers;
DROP FUNCTION run_without_catalog_hooks(text);
