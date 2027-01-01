\set VERBOSITY terse
CREATE SCHEMA shop;
SET search_path = shop;
CREATE TABLE product (id integer PRIMARY KEY, sku text NOT NULL UNIQUE, name text);
CREATE TABLE price (id integer PRIMARY KEY, sku text NOT NULL REFERENCES product (sku) ON DELETE CASCADE);
CREATE TABLE step (id integer PRIMARY KEY, price integer REFERENCES price ON DELETE CASCADE);
CREATE TABLE link (id integer PRIMARY KEY, product integer REFERENCES product ON DELETE SET NULL, note text);
CREATE TABLE shelf (id integer PRIMARY KEY, product integer DEFAULT 0 REFERENCES product ON DELETE SET DEFAULT);
INSERT INTO product SELECT n, 'sku ' || n, 'made' FROM generate_series(0, 10) AS n;
INSERT INTO price SELECT n * 10 + place, 'sku ' || n FROM generate_series(1, 10) AS n, generate_series(0, 1) AS place;
INSERT INTO step SELECT id * 10, id FROM price;
INSERT INTO link SELECT n * 10 + place, n, 'made' FROM generate_series(1, 10) AS n, generate_series(0, 1) AS place;
INSERT INTO shelf SELECT n * 10, n FROM generate_series(1, 10) AS n;
SELECT rowbranch.enable('product'), rowbranch.enable('price'), rowbranch.enable('step'), rowbranch.enable('link'), rowbranch.enable('shelf');
CREATE FUNCTION rows_of(product_id integer) RETURNS TABLE (tbl text, rows_read text) LANGUAGE sql AS $$
    SELECT 'product', string_agg(name, ' ') FROM product WHERE id = product_id
    UNION ALL SELECT 'price', string_agg(id::text, ' ' ORDER BY id) FROM price WHERE id / 10 = product_id
    UNION ALL SELECT 'step', string_agg(id::text, ' ' ORDER BY id) FROM step WHERE id / 100 = product_id
    UNION ALL SELECT 'link', string_agg(concat_ws(' ', id, coalesce(product::text, 'none'), note), ', ' ORDER BY id) FROM link WHERE id / 10 = product_id
    UNION ALL SELECT 'shelf', string_agg(concat_ws(' ', id, product), ', ' ORDER BY id) FROM shelf WHERE id / 10 = product_id
$$;
CREATE FUNCTION listed(giver text) RETURNS TABLE (tbl regclass, pk jsonb, columns text[]) LANGUAGE sql AS $$
    SELECT tbl, pk, columns FROM rowbranch.conflicts_from(giver) ORDER BY tbl, pk
$$;
SELECT rowbranch.create_branch('b');

\echo == the branch deleted the product, main changed it
SET rowbranch.branch = 'b';
UPDATE link SET note = 'b' WHERE id = 11;
DELETE FROM product WHERE id IN (1, 9);
RESET rowbranch.branch;
UPDATE product SET name = 'main' WHERE id = 1;
BEGIN;
SELECT tbl, pk, branch_row, parent_row, columns FROM rowbranch.conflicts('b') ORDER BY tbl, pk;
SELECT count(*) AS lists_left_behind FROM pg_backend_memory_contexts WHERE name = 'rows kept by pg_rowbranch';
COMMIT;
SELECT rowbranch.resolve('b', 'product', '{"id": 1}', 'mine');
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('b');
\set VERBOSITY terse
SELECT rowbranch.resolve('b', 'price', '{"id": 10}', 'mine');
SELECT rowbranch.resolve('b', 'price', '{"id": 11}', 'theirs');
SELECT rowbranch.resolve('b', 'link', '{"id": 10}', 'theirs');
SELECT rowbranch.resolve('b', 'link', '{"id": 11}', 'mine');
SELECT rowbranch.resolve('b', 'shelf', '{"id": 10}', 'mine');
SELECT * FROM listed('b');
SELECT rowbranch.merge('b');
SELECT rowbranch.resolve('b', 'step', '{"id": 100}', 'mine');
SELECT rowbranch.resolve('b', 'step', '{"id": 100}', 'undecided');
SELECT * FROM listed('b');
SELECT rowbranch.resolve('b', 'step', '{"id": 100}', 'mine');
SELECT rowbranch.merge('b') AS rows_b_changed;
SELECT * FROM rows_of(1);
SELECT count(*) AS products_left FROM product WHERE id = 9;

\echo == main deleted the product, the branch changed it
SET rowbranch.branch = 'b';
UPDATE product SET name = 'b' WHERE id IN (2, 3);
UPDATE link SET note = 'b' WHERE id = 21;
RESET rowbranch.branch;
DELETE FROM product WHERE id IN (2, 3);
SELECT rowbranch.resolve('b', 'product', '{"id": 3}', 'mine');
SELECT rowbranch.resolve('b', 'price', '{"id": 30}', 'mine');
SELECT * FROM listed('b');
SELECT rowbranch.resolve('b', 'product', '{"id": 2}', 'theirs');
SELECT rowbranch.merge('b');
SELECT rowbranch.resolve('b', 'product', '{"id": 2}', 'undecided');
SELECT rowbranch.resolve('b', 'price', '{"id": 20}', 'theirs');
SELECT rowbranch.resolve('b', 'price', '{"id": 21}', 'mine');
SELECT rowbranch.resolve('b', 'link', '{"id": 20}', 'mine');
SELECT rowbranch.resolve('b', 'link', '{"id": 21}', 'theirs');
SELECT rowbranch.resolve('b', 'shelf', '{"id": 20}', 'theirs');
SELECT * FROM listed('b');
SELECT rowbranch.resolve('b', 'step', '{"id": 200}', 'theirs');
SELECT rowbranch.merge_from('b') AS rows_main_took;
SELECT * FROM rows_of(2);
SELECT count(*) AS decisions_left FROM rowbranch.decisions;

\echo == the branch takes from main, which deleted the product
SELECT rowbranch.merge('b');
SELECT rowbranch.create_branch('below', 'b');
SET rowbranch.branch = 'b';
UPDATE product SET name = 'b' WHERE id = 4;
UPDATE link SET note = 'b' WHERE id = 40;
RESET rowbranch.branch;
UPDATE link SET note = 'main' WHERE id = 41;
DELETE FROM product WHERE id = 4;
SET rowbranch.branch = 'b';
SELECT rowbranch.resolve('main', 'product', '{"id": 4}', 'mine');
SELECT rowbranch.merge_from('main');
SELECT rowbranch.resolve('main', 'price', '{"id": 41}', 'theirs');
SELECT count(rowbranch.resolve('main', tbl, pk, 'mine')) AS decided FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main') AS rows_b_took;
SELECT * FROM rows_of(4);
SELECT tbl, pk, op FROM rowbranch.diff('b') ORDER BY tbl, pk;
SET rowbranch.branch = 'below';
SELECT * FROM rows_of(4);
SELECT rowbranch.merge_from('b') AS rows_below_took;
SELECT * FROM rows_of(4);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('below');

\echo == a product written back on one side is asked about by the other, and left deleted later it is not
SET rowbranch.branch = 'b';
UPDATE product SET name = 'b' WHERE id = 5;
RESET rowbranch.branch;
DELETE FROM product WHERE id = 5;
SELECT rowbranch.resolve('b', 'product', '{"id": 5}', 'theirs');
SET rowbranch.branch = 'b';
SELECT * FROM listed('main');
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
DELETE FROM product WHERE id = 5;
SELECT rowbranch.resolve('b', 'product', '{"id": 5}', 'mine');
SELECT * FROM listed('b');
SET rowbranch.branch = 'b';
UPDATE product SET name = 'b' WHERE id = 10;
RESET rowbranch.branch;
DELETE FROM product WHERE id = 10;
SELECT rowbranch.resolve('b', 'product', '{"id": 10}', 'theirs');
SET rowbranch.branch = 'b';
DELETE FROM product WHERE id = 10;
RESET rowbranch.branch;
UPDATE product SET name = 'main' WHERE id = 10;
SELECT * FROM listed('b');
SELECT rowbranch.resolve('b', 'product', '{"id": 10}', 'mine');
SELECT rowbranch.merge('b') AS rows_b_changed;
SELECT * FROM rows_of(5);

\echo == rows that reference their own table, and a row with two parents
CREATE TABLE tree (a integer, id integer, up integer, note text, PRIMARY KEY (a, id), FOREIGN KEY (a, up) REFERENCES tree ON DELETE CASCADE);
CREATE TABLE leaf (id integer PRIMARY KEY, a integer, tree integer, product integer REFERENCES product ON DELETE SET NULL, note text, FOREIGN KEY (a, tree) REFERENCES tree ON DELETE SET NULL (tree));
INSERT INTO tree VALUES (1, 1, NULL, 'root'), (1, 2, 1, 'made'), (1, 3, 2, 'made'), (1, 4, 3, 'made'), (1, 5, 6, 'made'), (1, 6, 5, 'made'), (1, 7, NULL, 'made');
INSERT INTO leaf VALUES (1, 1, 4, 6, 'made'), (2, 1, 3, 6, 'made'), (3, 1, 7, 6, 'made');
SELECT rowbranch.enable('tree'), rowbranch.enable('leaf');
SELECT rowbranch.create_branch('c');
SET rowbranch.branch = 'c';
DELETE FROM tree WHERE id IN (1, 5);
UPDATE product SET name = 'c' WHERE id = 6;
UPDATE tree SET note = 'c' WHERE id = 7;
UPDATE leaf SET note = 'c' WHERE id = 1;
UPDATE leaf SET product = NULL WHERE id = 2;
RESET rowbranch.branch;
UPDATE tree SET note = 'main' WHERE id IN (1, 3, 5);
UPDATE leaf SET note = 'main' WHERE id = 1;
UPDATE leaf SET tree = NULL WHERE id = 2;
DELETE FROM product WHERE id = 6;
DELETE FROM tree WHERE id = 7;
SELECT * FROM listed('c') WHERE tbl IN ('tree'::regclass, 'leaf'::regclass);
SELECT rowbranch.resolve('c', 'product', '{"id": 6}', 'theirs');
SELECT rowbranch.resolve('c', 'tree', '{"a": 1, "id": 7}', 'mine');
SELECT * FROM listed('c') WHERE pk = '{"id": 3}';
SELECT rowbranch.resolve('c', 'leaf', '{"id": 3}', 'theirs');
SELECT count(rowbranch.resolve('c', tbl, pk, 'mine')) AS decided FROM rowbranch.conflicts_from('c');
SELECT rowbranch.merge('c') AS rows_c_changed;
SELECT * FROM tree ORDER BY id;
SELECT * FROM leaf ORDER BY id;

\echo == a row that changed with the key SET NULL took from the row it references
CREATE TABLE badge (id integer PRIMARY KEY, product integer UNIQUE REFERENCES product ON DELETE SET NULL, name text, shown integer GENERATED ALWAYS AS (product * 10) STORED UNIQUE);
CREATE TABLE print (id integer PRIMARY KEY, badge integer REFERENCES badge (product) ON UPDATE CASCADE);
CREATE TABLE poster (id integer PRIMARY KEY, shown integer REFERENCES badge (shown) ON UPDATE CASCADE);
INSERT INTO badge VALUES (1, 1), (2, 6), (3, 2), (4, 4), (5, 0);
INSERT INTO print VALUES (1, 1), (2, 6), (5, 0);
INSERT INTO poster VALUES (4, 40);
SELECT rowbranch.enable('badge'), rowbranch.enable('print'), rowbranch.enable('poster');
SELECT rowbranch.create_branch('e');
SET rowbranch.branch = 'e';
DELETE FROM product WHERE id IN (1, 2, 4);
UPDATE product SET name = 'e' WHERE id = 6;
UPDATE badge SET name = 'e' WHERE id = 5;
RESET rowbranch.branch;
UPDATE product SET name = 'again' WHERE id IN (1, 2, 4);
DELETE FROM product WHERE id = 6;
UPDATE badge SET name = 'main', product = NULL WHERE id = 5;
SELECT rowbranch.resolve('e', 'badge', '{"id": 5}', 'theirs');
SELECT rowbranch.resolve('e', 'product', '{"id": 4}', 'mine');
SELECT rowbranch.resolve('e', 'badge', '{"id": 4}', 'mine');
SELECT rowbranch.resolve('e', 'product', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('e', 'product', '{"id": 6}', 'theirs');
SELECT rowbranch.resolve('e', 'badge', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('e', 'badge', '{"id": 2}', 'theirs');
SELECT rowbranch.resolve('e', 'badge', '{"id": 3}', 'mine');
SELECT rowbranch.resolve('e', 'badge', '{"id": 1}', 'theirs');
SELECT rowbranch.resolve('e', 'badge', '{"id": 2}', 'mine');
SELECT * FROM badge ORDER BY id;
SELECT * FROM print ORDER BY id;
SELECT rowbranch.drop_branch('e');

\echo == a column under a rule, two rows given to resolve, and values stored otherwise
CREATE SCHEMA annex;
CREATE TABLE annex.room ();
CREATE TABLE stay (kind regclass, during daterange, code integer[] UNIQUE, note text, seen_at integer, beds integer, PRIMARY KEY (kind, during));
CREATE TABLE bill (id integer PRIMARY KEY, code integer[] REFERENCES stay (code) ON DELETE CASCADE, note text, offer integer[] REFERENCES stay (code) ON DELETE SET NULL);
INSERT INTO stay VALUES ('annex.room', '[2026-01-02,2026-01-04)', '{1,2}', 'made', 0), ('annex.room', '[2026-02-03,2026-02-04)', '{3}', 'made', 0), ('annex.room', '[2026-03-04,2026-03-05)', '{4}', 'made', 0);
INSERT INTO bill VALUES (1, '{1,2}', 'made'), (2, '{1,2}', 'made'), (3, '{3}', 'made'), (4, '{4}', 'made'), (5, NULL, 'made'), (6, NULL, 'made');
UPDATE bill SET offer = '{1,2}' WHERE id > 4;
SELECT rowbranch.enable('stay'), rowbranch.enable('bill'), rowbranch.set_merge_rule('stay', 'seen_at', 'mine');
SELECT rowbranch.create_branch('f');
SET datestyle = 'ISO, MDY';
SET rowbranch.branch = 'f';
UPDATE stay SET note = 'f' WHERE code = '{1,2}';
UPDATE stay SET seen_at = 1 WHERE code = '{3}';
UPDATE bill SET offer = ('{1,2,NULL}'::integer[])[1:2] WHERE id > 4;
DELETE FROM stay WHERE code = '{4}';
RESET rowbranch.branch;
DELETE FROM stay WHERE code IN ('{1,2}', '{3}');
UPDATE stay SET note = 'main' WHERE code = '{4}';
SELECT * FROM listed('f');
SELECT rowbranch.resolve('f', 'stay', '{"kind": "annex.room", "during": "[2026-03-04,2026-03-05)"}', 'mine');
SET datestyle = 'SQL, DMY';
SET search_path = shop, annex;
SELECT rowbranch.resolve('f', 'stay', '{"kind": "room", "during": "[02/01/2026,04/01/2026)"}', 'theirs');
SET datestyle = 'ISO, MDY';
SET search_path = shop;
SELECT * FROM listed('f');
UPDATE stay SET note = 'made' WHERE code = '{4}';
SET rowbranch.branch = 'f';
UPDATE stay SET beds = 2 WHERE code = '{1,2}';
UPDATE bill SET note = 'f' WHERE id = 2;
RESET rowbranch.branch;
SELECT * FROM listed('f');
SELECT rowbranch.resolve('f', 'bill', '{"id": 2}', 'theirs', NULL, '{"id": 2, "code": [1, 2], "note": "made", "offer": null}');
SELECT rowbranch.resolve('f', 'bill', '{"id": 2}', 'theirs', NULL, '{"id": 2, "code": [1, 2], "note": "f", "offer": null}');
SELECT rowbranch.resolve('f', 'bill', '{"id": 1}', 'mine');
SELECT rowbranch.resolve('f', 'bill', '{"id": 5}', 'theirs');
SELECT rowbranch.resolve('f', 'bill', '{"id": 6}', 'mine');
SELECT rowbranch.merge('f') AS rows_f_changed;
SELECT kind, during, note, beds FROM stay ORDER BY during;
SELECT id, note, offer FROM bill ORDER BY id;
SELECT rowbranch.drop_branch('f');
RESET datestyle;

\echo == a role that a policy keeps a child from, and one without rights on the table of the children
CREATE ROLE regress_rb_clerk;
GRANT USAGE ON SCHEMA rowbranch, shop TO regress_rb_clerk;
GRANT EXECUTE ON FUNCTION rowbranch.merge(text), rowbranch.conflicts_from(text), rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_clerk;
GRANT ALL ON product, price, step, link TO regress_rb_clerk;
ALTER TABLE price ENABLE ROW LEVEL SECURITY;
CREATE POLICY all_but_one ON price USING (id <> 71);
DELETE FROM step WHERE id = 710;
DELETE FROM shelf WHERE id IN (70, 80);
SELECT rowbranch.create_branch('d');
SET rowbranch.branch = 'd';
DELETE FROM product WHERE id = 8;
RESET rowbranch.branch;
UPDATE product SET name = 'main' WHERE id = 8;
SET ROLE regress_rb_clerk;
SELECT count(rowbranch.resolve('d', tbl, pk, 'mine')) AS decided FROM rowbranch.conflicts_from('d');
SELECT rowbranch.merge('d') AS rows_d_changed;
RESET ROLE;
SELECT * FROM rows_of(8);
SET rowbranch.branch = 'd';
DELETE FROM product WHERE id = 7;
RESET rowbranch.branch;
UPDATE product SET name = 'main' WHERE id = 7;
SET ROLE regress_rb_clerk;
SELECT count(rowbranch.resolve('d', tbl, pk, 'mine')) AS decided FROM rowbranch.conflicts_from('d');
SELECT rowbranch.resolve('d', 'price', '{"id": 71}', 'mine');
SELECT rowbranch.merge('d');
RESET ROLE;
SELECT rowbranch.resolve('d', 'price', '{"id": 71}', 'mine');
SET ROLE regress_rb_clerk;
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('d');
\set VERBOSITY terse
RESET ROLE;
SELECT rowbranch.merge('d') AS rows_d_changed;
SELECT * FROM rows_of(7);
REVOKE ALL ON step FROM regress_rb_clerk;
SET rowbranch.branch = 'd';
UPDATE product SET name = 'd' WHERE id = 8;
RESET rowbranch.branch;
DELETE FROM product WHERE id = 8;
SET ROLE regress_rb_clerk;
SELECT * FROM listed('d');
SELECT rowbranch.resolve('d', 'product', '{"id": 8}', 'theirs');
SELECT rowbranch.resolve('d', 'price', '{"id": 80}', 'theirs');
RESET ROLE;

\echo == a table rewritten and a column of its key renamed before the merge
CREATE TABLE crate (size real PRIMARY KEY, label text);
CREATE TABLE bottle (id integer PRIMARY KEY, size real REFERENCES crate ON DELETE CASCADE, filled integer);
INSERT INTO crate SELECT n / 10.0, 'made' FROM generate_series(1, 3) AS n;
INSERT INTO bottle SELECT n, n / 10.0 FROM generate_series(1, 3) AS n;
SELECT rowbranch.enable('crate'), rowbranch.enable('bottle'), rowbranch.create_branch('cellar');
DELETE FROM crate;
SET rowbranch.branch = 'cellar';
UPDATE crate SET label = 'cellar';
RESET rowbranch.branch;
SELECT count(rowbranch.resolve('cellar', 'crate', pk, 'theirs')) FROM rowbranch.conflicts_from('cellar') WHERE tbl = 'crate'::regclass AND (pk->>'size')::real < 0.25;
SELECT rowbranch.resolve('cellar', 'bottle', '{"id": 2}', 'mine');
SELECT * FROM listed('cellar');
ALTER TABLE bottle ALTER COLUMN filled TYPE bigint;
SELECT * FROM listed('cellar');
ALTER TABLE crate RENAME COLUMN size TO litres;
SELECT * FROM listed('cellar');
CREATE FUNCTION label_again() RETURNS event_trigger LANGUAGE plpgsql AS $$ BEGIN UPDATE crate SET label = label; END $$;
CREATE EVENT TRIGGER a_first ON ddl_command_end WHEN TAG IN ('ALTER TABLE') EXECUTE FUNCTION label_again();
ALTER TABLE crate ALTER COLUMN litres TYPE double precision;
DROP EVENT TRIGGER a_first;
SELECT * FROM listed('cellar');
SELECT rowbranch.merge('cellar');
SELECT count(rowbranch.resolve('cellar', tbl, pk, 'theirs')) FROM rowbranch.conflicts_from('cellar');
SELECT rowbranch.merge('cellar');
SELECT * FROM crate LEFT JOIN bottle ON size = litres ORDER BY litres;
SELECT rowbranch.drop_branch('cellar');
DROP FUNCTION label_again();

\echo == a row kept by a decision breaks a constraint added NOT VALID
UPDATE bottle SET filled = -id;
ALTER TABLE bottle ADD CONSTRAINT poured CHECK (filled > 0) NOT VALID;
SELECT rowbranch.create_branch('cellar');
DELETE FROM crate WHERE label = 'cellar' AND litres < 0.15;
SET rowbranch.branch = 'cellar';
UPDATE crate SET label = 'kept';
SELECT count(rowbranch.resolve('main', tbl, pk, 'mine')) FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main');
UPDATE bottle SET filled = 1 WHERE id = 1;
SELECT rowbranch.merge_from('main');
SELECT * FROM bottle ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('cellar');

\echo == the children follow the side that changed them once a side has set back what it did to the row
CREATE TABLE cup (id integer PRIMARY KEY, colour text);
CREATE TABLE lid (id integer PRIMARY KEY, cup integer REFERENCES cup ON DELETE CASCADE, colour text DEFAULT 'white');
CREATE TABLE knob (id integer PRIMARY KEY, lid integer REFERENCES lid ON DELETE CASCADE);
INSERT INTO cup SELECT n, 'white' FROM generate_series(1, 5) AS n;
INSERT INTO lid SELECT n, n FROM generate_series(1, 5) AS n;
INSERT INTO knob SELECT n, n FROM generate_series(1, 5) AS n;
SELECT rowbranch.enable('cup'), rowbranch.enable('lid'), rowbranch.enable('knob'), rowbranch.create_branch('board');
SET rowbranch.branch = 'board';
UPDATE cup SET colour = 'red';
RESET rowbranch.branch;
DELETE FROM cup;
SELECT count(rowbranch.resolve('board', tbl, pk, 'theirs')) FROM rowbranch.conflicts_from('board') WHERE tbl = 'cup'::regclass;
SELECT rowbranch.resolve('board', 'lid', '{"id": 4}', 'theirs'), rowbranch.resolve('board', 'lid', '{"id": 5}', 'theirs');
DELETE FROM cup WHERE id = 1;
UPDATE cup SET colour = 'white' WHERE id = 3;
SELECT * FROM listed('board');
SET rowbranch.branch = 'board';
UPDATE cup SET colour = 'white' WHERE id IN (1, 2, 5);
SELECT * FROM listed('main');
RESET rowbranch.branch;
SELECT * FROM listed('board');
DELETE FROM lid WHERE id = 5;
SELECT * FROM listed('board');
SET rowbranch.branch = 'board';
UPDATE lid SET colour = 'red' WHERE id = 5;
RESET rowbranch.branch;
SELECT rowbranch.resolve('board', 'lid', '{"id": 5}', 'theirs');
SELECT * FROM listed('board');
SET rowbranch.branch = 'board';
UPDATE lid SET colour = 'white' WHERE id = 5;
RESET rowbranch.branch;
SELECT * FROM listed('board');

\echo == a row written back is remembered until the next merge
SELECT count(rowbranch.resolve('board', tbl, pk, 'theirs')) FROM rowbranch.conflicts_from('board');
SELECT rowbranch.merge('board') AS rows_board_changed;
DELETE FROM knob WHERE id = 4;
INSERT INTO cup VALUES (6, 'white');
INSERT INTO lid VALUES (6, 6);
INSERT INTO knob VALUES (6, 6);
SELECT rowbranch.merge('board') AS rows_board_changed;
UPDATE cup SET colour = 'blue' WHERE id = 6;
SET rowbranch.branch = 'board';
DELETE FROM cup WHERE id = 6;
SELECT rowbranch.resolve('main', 'cup', '{"id": 6}', 'theirs'), rowbranch.resolve('main', 'lid', '{"id": 6}', 'theirs'), rowbranch.resolve('main', 'knob', '{"id": 6}', 'theirs');
SELECT rowbranch.merge_from('main') AS rows_main_changed;
DELETE FROM knob WHERE id = 6;
SELECT * FROM listed('main');
RESET rowbranch.branch;

\echo == a row written back is known by the name its key has under another search_path
CREATE SCHEMA cupboard;
CREATE TABLE cupboard.drawer ();
CREATE TABLE plank (drawer regclass PRIMARY KEY, colour text);
CREATE TABLE nail (id integer PRIMARY KEY, drawer regclass REFERENCES plank ON DELETE CASCADE);
INSERT INTO plank VALUES ('cupboard.drawer', 'made');
INSERT INTO nail VALUES (1, 'cupboard.drawer');
SELECT rowbranch.enable('plank'), rowbranch.enable('nail'), rowbranch.create_branch('planks');
UPDATE plank SET colour = 'main';
SET rowbranch.branch = 'planks';
DELETE FROM plank;
SELECT set_config('search_path', current_setting('search_path') || ', cupboard', false) AS path_with_the_drawer, current_setting('search_path') AS path_before \gset
SELECT rowbranch.resolve('main', 'plank', '{"drawer": "drawer"}', 'theirs');
DELETE FROM plank;
SELECT rowbranch.resolve('main', 'plank', '{"drawer": "drawer"}', 'mine');
SELECT rowbranch.merge_from('main') AS rows_main_changed;
SELECT set_config('search_path', :'path_before', false) = :'path_before' AS path_is_back;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('planks');

\echo == a child written back whose key is written otherwise after its table is rewritten
CREATE TABLE reel (id date PRIMARY KEY, note text);
CREATE TABLE scene (id date PRIMARY KEY, shot integer UNIQUE, reel date REFERENCES reel ON DELETE CASCADE);
CREATE TABLE frame (id integer PRIMARY KEY, shot integer REFERENCES scene (shot) ON DELETE CASCADE);
INSERT INTO reel VALUES ('2020-01-01', 'made');
INSERT INTO scene VALUES ('2020-01-01', 1, '2020-01-01');
INSERT INTO frame VALUES (1, 1);
SELECT rowbranch.enable('reel'), rowbranch.enable('scene'), rowbranch.enable('frame'), rowbranch.create_branch('film');
DELETE FROM reel;
SET rowbranch.branch = 'film';
UPDATE reel SET note = 'film';
RESET rowbranch.branch;
SELECT rowbranch.resolve('film', 'reel', '{"id": "2020-01-01"}', 'theirs');
SELECT rowbranch.resolve('film', 'scene', '{"id": "2020-01-01"}', 'theirs');
SELECT * FROM listed('film');
ALTER TABLE scene ALTER COLUMN id TYPE timestamp;
SELECT * FROM listed('film');
SELECT rowbranch.merge('film');

\echo == a row is set back while a column with a merge rule still differs
CREATE TABLE ball (id integer PRIMARY KEY, note text, uses integer DEFAULT 0);
CREATE TABLE throw (id integer PRIMARY KEY, ball integer REFERENCES ball ON DELETE CASCADE);
INSERT INTO ball VALUES (1, 'made');
INSERT INTO throw VALUES (1, 1);
SELECT rowbranch.enable('ball'), rowbranch.enable('throw'), rowbranch.set_merge_rule('ball', 'uses', 'mine'), rowbranch.create_branch('game');
DELETE FROM ball;
SET rowbranch.branch = 'game';
UPDATE ball SET note = 'game', uses = 3;
RESET rowbranch.branch;
SELECT rowbranch.resolve('game', 'ball', '{"id": 1}', 'theirs');
SELECT * FROM listed('game');
SET rowbranch.branch = 'game';
UPDATE ball SET note = 'made';
RESET rowbranch.branch;
SELECT * FROM listed('game');
SELECT rowbranch.merge('game') AS rows_game_changed;
SELECT * FROM ball LEFT JOIN throw ON ball = ball.id;

\echo == a child is not written back for another row than the one it referenced
CREATE TABLE berth (id integer PRIMARY KEY, number integer UNIQUE, boat text);
CREATE TABLE sailor (id integer PRIMARY KEY, berth integer REFERENCES berth (number) ON UPDATE CASCADE ON DELETE CASCADE, note text);
INSERT INTO berth VALUES (1, 10, 'ann'), (2, 20, 'bob'), (3, 30, 'cy');
INSERT INTO sailor VALUES (1, 10, 'made');
SELECT rowbranch.enable('berth'), rowbranch.enable('sailor'), rowbranch.create_branch('port');
CREATE FUNCTION tried(on_main text, on_port text, called_on text, VARIADIC calls text[]) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    call text;
    boats text;
    answers text[] := '{}';
BEGIN
    PERFORM set_config('rowbranch.branch', 'main', true);
    EXECUTE on_main;
    PERFORM set_config('rowbranch.branch', 'port', true);
    EXECUTE on_port;
    PERFORM set_config('rowbranch.branch', called_on, true);
    FOREACH call IN ARRAY calls LOOP
        BEGIN
            EXECUTE 'SELECT rowbranch.' || call;
            SELECT coalesce(string_agg(boat, ' '), 'none') INTO boats FROM sailor JOIN berth ON number = berth;
            answers := answers || boats;
        EXCEPTION WHEN OTHERS THEN
            answers := answers || (SQLSTATE || CASE SQLERRM WHEN 'update or delete on table "berth" violates foreign key constraint "sailor_berth_fkey" on table "sailor"' THEN '' ELSE ' ' || SQLERRM END);
        END;
    END LOOP;
    RAISE EXCEPTION USING ERRCODE = 'RB000', MESSAGE = array_to_string(answers, ', ');
EXCEPTION WHEN SQLSTATE 'RB000' THEN
    RETURN SQLERRM;
END
$$;
\set hands_over 'UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 3;'
\set replaces 'DELETE FROM berth WHERE id = 1; INSERT INTO berth VALUES (5, 10, ''eve'');'
\set points_at_the_new_one 'UPDATE sailor SET berth = 20; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 3; UPDATE sailor SET berth = 10, note = ''of cy'';'
\set points_at_a_row_added 'DELETE FROM sailor; UPDATE berth SET number = 11 WHERE id = 1; INSERT INTO berth VALUES (8, 10, ''new''); INSERT INTO sailor VALUES (1, 10, ''of new'');'
\set of_port 'resolve(''port'', ''sailor'', ''{"id": 1}'', ''theirs'')'
\set of_main 'resolve(''main'', ''sailor'', ''{"id": 1}'', ''theirs'')'
SELECT tried(:'replaces', 'UPDATE berth SET boat = ''ann of port'' WHERE id = 1; UPDATE sailor SET note = ''port''', 'main',
             'resolve(''port'', ''berth'', ''{"id": 1}'', ''mine'')', :'of_port') AS row_replaced_on_main,
       tried('UPDATE berth SET boat = ''ann of main'' WHERE id = 1; UPDATE sailor SET note = ''main''', :'replaces', 'port',
             'resolve(''main'', ''berth'', ''{"id": 1}'', ''mine'')', :'of_main') AS row_replaced_on_port;
SELECT tried('DELETE FROM sailor; ' || :'hands_over', 'UPDATE sailor SET note = ''port''', 'main', :'of_port', 'merge(''port'')') AS value_handed_over_on_main,
       tried('UPDATE sailor SET note = ''main''', 'DELETE FROM sailor; ' || :'hands_over', 'port', :'of_main', 'merge_from(''main'')') AS value_handed_over_on_port;
SELECT tried('UPDATE sailor SET berth = 30; UPDATE berth SET number = 21 WHERE id = 2; UPDATE berth SET number = 20 WHERE id = 1', 'UPDATE sailor SET berth = 20', 'main', :'of_port') AS reference_alone_on_main,
       tried('UPDATE sailor SET berth = 20', 'UPDATE sailor SET berth = 30; UPDATE berth SET number = 21 WHERE id = 2; UPDATE berth SET number = 20 WHERE id = 1', 'port', :'of_main') AS reference_alone_on_port;
SELECT tried('DELETE FROM sailor', :'points_at_the_new_one', 'main', :'of_port', 'merge(''port'')') AS handed_over_by_port,
       tried(:'points_at_the_new_one', 'DELETE FROM sailor', 'port', :'of_main', 'merge_from(''main'')') AS handed_over_by_main,
       tried('DELETE FROM sailor', :'points_at_a_row_added', 'main', :'of_port', 'merge(''port'')') AS given_to_a_row_added_by_port;
SELECT tried('UPDATE sailor SET berth = 20; ' || :'hands_over' || 'UPDATE sailor SET berth = 10, note = ''main''', 'UPDATE sailor SET note = ''port''', 'main', :'of_port', 'merge(''port'')') AS both_read_the_value,
       tried('DELETE FROM sailor; UPDATE berth SET number = 31 WHERE id = 3', :'points_at_the_new_one', 'main', 'resolve(''port'', ''berth'', ''{"id": 3}'', ''mine'')', :'of_port', 'merge(''port'')') AS value_not_taken_by_main;
\set gives_it_to_bob 'DELETE FROM sailor; UPDATE berth SET number = 11 WHERE id = 1; UPDATE berth SET number = 10 WHERE id = 2;'
\set bob_of_port 'resolve(''port'', ''berth'', ''{"id": 2}'', ''theirs'')'
SELECT tried(:'gives_it_to_bob', :'points_at_the_new_one', 'main', :'of_port', 'merge(''port'')') AS handed_to_two_rows,
       tried(:'gives_it_to_bob' || 'UPDATE berth SET number = 31 WHERE id = 3', :'points_at_the_new_one', 'main', 'resolve(''port'', ''berth'', ''{"id": 3}'', ''mine'')', :'of_port') AS handed_to_two_rows_and_kept,
       tried('DELETE FROM sailor; ' || :'hands_over', :'points_at_the_new_one', 'main', :'of_port', 'merge(''port'')') AS handed_to_one_row;
SELECT tried(:'gives_it_to_bob', :'points_at_the_new_one' || 'UPDATE berth SET number = 21 WHERE id = 2', 'main', :'of_port', :'bob_of_port') AS holder_moved_with_its_children;
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON DELETE SET NULL;
SELECT tried(:'gives_it_to_bob', :'points_at_the_new_one' || 'DELETE FROM berth WHERE id = 2', 'main', :'of_port', :'bob_of_port') AS holder_deleted_with_set_null;
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) DEFERRABLE INITIALLY DEFERRED;
SELECT tried(:'gives_it_to_bob', :'points_at_the_new_one' || 'UPDATE berth SET number = 21 WHERE id = 2', 'main', :'of_port', :'bob_of_port', 'merge(''port'')') AS holder_decided_last;
ALTER TABLE sailor DROP CONSTRAINT sailor_berth_fkey, ADD CONSTRAINT sailor_berth_fkey FOREIGN KEY (berth) REFERENCES berth (number) ON UPDATE CASCADE ON DELETE CASCADE;
SET session_replication_role = replica;
SELECT tried('DELETE FROM sailor; ' || :'hands_over', 'UPDATE sailor SET note = ''port''', 'main', :'of_port', 'merge(''port'')') AS no_key_asked;
RESET session_replication_role;
SET rowbranch.branch = 'port';
UPDATE sailor SET note = 'port';
RESET rowbranch.branch;
DELETE FROM sailor;
UPDATE berth SET number = 11 WHERE id = 1;
UPDATE berth SET number = 10 WHERE id = 3;
\set VERBOSITY default
SELECT rowbranch.resolve('port', 'sailor', '{"id": 1}', 'theirs');
\set VERBOSITY terse
SELECT rowbranch.resolve('port', 'sailor', '{"id": 1}', 'mine');
SELECT rowbranch.merge('port') AS rows_port_changed;

CREATE TABLE quay (id integer PRIMARY KEY, number integer UNIQUE);
CREATE TABLE cargo (id integer PRIMARY KEY, quay integer REFERENCES quay (number) ON DELETE CASCADE, note text);
INSERT INTO quay SELECT n, n FROM generate_series(1, 5000) AS n;
INSERT INTO cargo VALUES (1, 7, 'made');
SELECT rowbranch.enable('quay'), rowbranch.enable('cargo'), rowbranch.create_branch('harbour');
VACUUM ANALYZE quay;
SET rowbranch.branch = 'harbour';
UPDATE cargo SET note = 'harbour';
RESET rowbranch.branch;
DELETE FROM cargo;
BEGIN;
SELECT seq_scan AS scans_before FROM pg_stat_xact_user_tables WHERE relid = 'quay'::regclass \gset
SELECT rowbranch.resolve('harbour', 'cargo', '{"id": 1}', 'theirs');
SELECT seq_scan - :scans_before AS whole_reads_of_quay FROM pg_stat_xact_user_tables WHERE relid = 'quay'::regclass;
COMMIT;

\echo == a key is not given back without the rows that ON UPDATE SET NULL changed
CREATE TABLE dial (id integer PRIMARY KEY, turns integer, points_at integer GENERATED ALWAYS AS (turns % 10) STORED UNIQUE);
CREATE TABLE hand (id integer PRIMARY KEY, dial integer REFERENCES dial (points_at) ON UPDATE SET NULL);
INSERT INTO dial VALUES (1, 1);
INSERT INTO hand VALUES (1, 1);
SELECT rowbranch.enable('dial'), rowbranch.enable('hand'), rowbranch.create_branch('clock');
SET rowbranch.branch = 'clock';
UPDATE dial SET turns = 2;
RESET rowbranch.branch;
UPDATE dial SET turns = 11;
SET rowbranch.branch = 'clock';
SELECT rowbranch.resolve('main', 'dial', '{"id": 1}', 'theirs');
SELECT dial.id, turns, hand.dial FROM dial, hand;
RESET rowbranch.branch;

\echo == what a type of the key runs is run as the role that calls
CREATE ROLE regress_rb_potter;
GRANT USAGE, CREATE ON SCHEMA shop TO regress_rb_potter;
GRANT USAGE ON SCHEMA rowbranch TO regress_rb_potter;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass), rowbranch.create_branch(text, text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.merge(text) TO regress_rb_potter;
SET ROLE regress_rb_potter;
CREATE FUNCTION runs_as_the_potter(value anyelement) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF current_user <> 'regress_rb_potter' THEN
        RAISE NOTICE 'a function of the type of a key runs as a superuser: %', (SELECT rolsuper FROM pg_roles WHERE rolname = current_user);
    END IF;
    RETURN true;
END
$$;
CREATE DOMAIN glaze AS integer CHECK (runs_as_the_potter(VALUE));
CREATE TYPE clay AS ENUM ('red', 'white');
CREATE FUNCTION clay_as_json(clay) RETURNS json LANGUAGE sql AS $$ SELECT to_json($1::text) WHERE shop.runs_as_the_potter($1) $$;
CREATE CAST (clay AS json) WITH FUNCTION clay_as_json(clay);
CREATE TABLE pot (glaze glaze, clay clay, note text, PRIMARY KEY (glaze, clay));
CREATE TABLE handle (id integer PRIMARY KEY, glaze glaze, clay clay, FOREIGN KEY (glaze, clay) REFERENCES pot ON DELETE CASCADE);
INSERT INTO pot VALUES (1, 'red', 'made');
INSERT INTO handle VALUES (1, 1, 'red');
SELECT rowbranch.enable('pot'), rowbranch.enable('handle'), rowbranch.create_branch('kiln');
SET rowbranch.branch = 'kiln';
UPDATE pot SET note = 'kiln';
RESET rowbranch.branch;
DELETE FROM pot;
SELECT rowbranch.resolve('kiln', 'pot', '{"glaze": 1, "clay": "red"}', 'theirs');
ALTER TABLE pot ALTER COLUMN note TYPE varchar(20);
SELECT rowbranch.resolve('kiln', 'handle', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('kiln');
RESET ROLE;
SELECT 2::glaze AS made_by_a_superuser;

\echo == rows in conflict are told of before a foreign key is asked about the others
CREATE TABLE tray (id integer PRIMARY KEY, label text);
CREATE TABLE on_tray (id integer PRIMARY KEY, tray integer REFERENCES tray, note text);
INSERT INTO tray VALUES (1, 'made'), (2, 'made'), (3, 'made');
INSERT INTO on_tray VALUES (1, 3, 'made'), (2, 3, 'made');
SELECT rowbranch.enable('tray'), rowbranch.enable('on_tray'), rowbranch.create_branch('tea');
DELETE FROM tray WHERE id = 1;
UPDATE on_tray SET note = 'main' WHERE id = 2;
INSERT INTO on_tray VALUES (20, 2, 'main');
SET rowbranch.branch = 'tea';
UPDATE tray SET label = 'tea' WHERE id = 1;
UPDATE on_tray SET tray = 1;
INSERT INTO on_tray VALUES (10, 1, 'tea');
DELETE FROM tray WHERE id = 2;
RESET rowbranch.branch;
SELECT tbl, pk FROM rowbranch.conflicts('tea');
\set VERBOSITY default
\set SHOW_CONTEXT never
SELECT rowbranch.merge('tea');
\set VERBOSITY terse
SELECT rowbranch.resolve('tea', 'tray', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('tea');
DELETE FROM on_tray WHERE id = 20;
SELECT rowbranch.merge('tea');
SELECT * FROM on_tray ORDER BY id;

\echo == merge_from asks a policy about the children on the branch that it writes
CREATE ROLE regress_rb_baker;
GRANT USAGE ON SCHEMA rowbranch, shop TO regress_rb_baker;
GRANT EXECUTE ON FUNCTION rowbranch.merge_from(text), rowbranch.conflicts_from(text), rowbranch.resolve(text, regclass, jsonb, text) TO regress_rb_baker;
CREATE TABLE oven (id integer PRIMARY KEY, label text);
CREATE TABLE loaf (id integer PRIMARY KEY, oven integer REFERENCES oven ON DELETE CASCADE, note text);
GRANT ALL ON oven, loaf TO regress_rb_baker;
ALTER TABLE loaf ENABLE ROW LEVEL SECURITY;
CREATE POLICY in_an_oven_that_is_seen ON loaf USING (EXISTS (SELECT 1 FROM oven WHERE oven.id = loaf.oven));
INSERT INTO oven VALUES (1, 'made');
INSERT INTO loaf VALUES (1, 1, 'made');
SELECT rowbranch.enable('oven'), rowbranch.enable('loaf'), rowbranch.create_branch('bakery');
SET rowbranch.branch = 'bakery';
UPDATE oven SET label = 'bakery';
UPDATE loaf SET note = 'bakery';
RESET rowbranch.branch;
DELETE FROM oven;
SET ROLE regress_rb_baker;
SET rowbranch.branch = 'bakery';
SELECT count(rowbranch.resolve('main', tbl, pk, 'mine')) AS decided FROM rowbranch.conflicts_from('main');
SELECT rowbranch.merge_from('main') AS rows_main_changed;
SELECT oven.label, loaf.note FROM oven JOIN loaf ON loaf.oven = oven.id;
RESET rowbranch.branch;
RESET ROLE;
DROP OWNED BY regress_rb_baker;
DROP ROLE regress_rb_baker;

SELECT count(rowbranch.drop_branch(name)) FROM rowbranch.branches() WHERE name IN ('b', 'c', 'd', 'board', 'film', 'game', 'port', 'harbour', 'clock', 'kiln', 'tea', 'bakery');
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'shop'::regnamespace);

\echo == a row set aside is listed while the server forgets each table it looked up
CREATE TABLE jar (id integer PRIMARY KEY, holds text);
CREATE TABLE jars_set_aside (jar jar);
INSERT INTO jars_set_aside VALUES (ROW(1, 'salt'));
SELECT count(set_config('debug_discard_caches', '1', false)) AS settings FROM pg_settings WHERE name = 'debug_discard_caches' AND max_val::integer > 0 \gset
SELECT rowbranch.row_as_listed(jar) FROM jars_set_aside;
RESET debug_discard_caches;
DROP OWNED BY regress_rb_clerk, regress_rb_potter CASCADE;
DROP ROLE regress_rb_clerk, regress_rb_potter;
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA shop, annex, cupboard CASCADE;
RESET client_min_messages;
\set VERBOSITY default
\set SHOW_CONTEXT errors
