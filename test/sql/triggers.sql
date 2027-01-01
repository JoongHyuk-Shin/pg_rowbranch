\set VERBOSITY terse
CREATE SCHEMA plain;
CREATE SCHEMA held;
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) VALUES (format('%s: %s %s of %s, depth %s, %s -> %s', TG_NAME, TG_WHEN, TG_OP, TG_TABLE_NAME, pg_trigger_depth(), OLD, NEW));
    RETURN coalesce(NEW, OLD);
END
$$;
CREATE FUNCTION set_book() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch_test.book', NEW.id::text, true);
    CASE split_part(NEW.note, ' ', 1)
        WHEN 'skip' THEN RETURN NULL;
        WHEN 'id' THEN NEW.id := split_part(NEW.note, ' ', 2);
        WHEN 'code' THEN NEW.code := split_part(NEW.note, ' ', 2);
        WHEN 'shelf' THEN NEW.shelf_id := split_part(NEW.note, ' ', 2);
        ELSE NEW.note := NEW.note || '!';
    END CASE;
    RETURN NEW;
END
$$;
CREATE FUNCTION set_twofold() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.note LIKE 'a %' THEN
        NEW.a := split_part(NEW.note, ' ', 2);
    END IF;
    NEW.note := NEW.note || '!';
    INSERT INTO log (line) VALUES (NEW.note);
    RETURN NEW;
END
$$;
CREATE FUNCTION keep_book() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE shelf SET name = name || '-' WHERE id = 1;
    INSERT INTO log (line) SELECT format('a book of %s leaves %s books', OLD.shelf_id, count(*)) FROM book WHERE shelf_id = OLD.shelf_id;
    RETURN CASE WHEN OLD.note = 'kept' THEN NULL ELSE OLD END;
END
$$;
CREATE FUNCTION count_books() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) SELECT format('%s sees %s books', TG_NAME, count(*)) FROM book WHERE shelf_id = OLD.id;
    RETURN NULL;
END
$$;
CREATE FUNCTION touch_shelf() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE shelf SET name = 'touched' WHERE id = NEW.shelf_id;
    RETURN NULL;
END
$$;
CREATE FUNCTION say_new_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) SELECT format('%s: new %s', TG_NAME, string_agg(n::text, ' ' ORDER BY n.id)) FROM n;
    RETURN NULL;
END
$$;
CREATE FUNCTION say_old_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) SELECT format('%s: old %s', TG_NAME, string_agg(o::text, ' ' ORDER BY o.id)) FROM o;
    RETURN NULL;
END
$$;
CREATE FUNCTION say_both_rows() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) SELECT format('%s: %s', TG_NAME, string_agg(format('%s -> %s', o, n), ' ' ORDER BY n.id)) FROM o JOIN n USING (id);
    RETURN NULL;
END
$$;
CREATE FUNCTION hush() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO log (line) VALUES (format('hushed by %s', NEW));
    PERFORM set_config('rowbranch_test.hushed', 'yes', true);
    RETURN NULL;
END
$$;
CREATE FUNCTION put_yearly() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.yearly := 99; RETURN NEW; END $$;
SELECT format('SET search_path = %s, public;', s), 'CREATE TABLE log (seq serial, line text)',
       'CREATE TABLE shelf (id integer PRIMARY KEY, name text)',
       'CREATE TABLE book (id integer PRIMARY KEY, lost integer, shelf_id integer REFERENCES shelf ON DELETE CASCADE, code text UNIQUE, note text, size integer GENERATED ALWAYS AS (length(note)) STORED)',
       'ALTER TABLE book DROP COLUMN lost',
       'INSERT INTO shelf VALUES (1, ''one''), (2, ''two''), (3, ''three'')',
       'INSERT INTO book VALUES (1, 1, ''a'', ''first''), (2, 1, ''b'', ''kept''), (3, 2, ''c'', ''third''), (4, 2, ''d'', ''fourth'')',
       'CREATE TRIGGER a_ahead_of_the_key AFTER DELETE ON shelf FOR EACH ROW EXECUTE FUNCTION count_books()',
       'CREATE TRIGGER z_behind_the_key AFTER DELETE ON shelf FOR EACH ROW EXECUTE FUNCTION count_books()',
       'ALTER TRIGGER a_ahead_of_the_key ON shelf RENAME TO "A_ahead_of_the_key"',
       'CREATE TRIGGER top AFTER UPDATE ON shelf FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION say()',
       'CREATE TRIGGER top_stated BEFORE UPDATE ON shelf FOR EACH STATEMENT WHEN (pg_trigger_depth() < 1) EXECUTE FUNCTION say()',
       'CREATE TRIGGER stated AFTER UPDATE OR DELETE ON shelf FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TRIGGER set_book BEFORE INSERT OR UPDATE ON book FOR EACH ROW EXECUTE FUNCTION set_book()',
       'CREATE TRIGGER keep_book BEFORE DELETE ON book FOR EACH ROW EXECUTE FUNCTION keep_book()',
       'CREATE TRIGGER said AFTER INSERT OR UPDATE OR DELETE ON book FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER said_of_code AFTER UPDATE OF code ON book FOR EACH ROW WHEN (OLD.code <> NEW.code) EXECUTE FUNCTION say()',
       'CREATE TRIGGER stated_ahead BEFORE INSERT OR UPDATE OR DELETE ON book FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TRIGGER stated_of_code AFTER UPDATE OF code ON book FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TRIGGER rows_new AFTER INSERT ON book REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows()',
       'CREATE TRIGGER rows_old AFTER DELETE ON book REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION say_old_rows()',
       'CREATE TRIGGER rows_both AFTER UPDATE ON book REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_both_rows()',
       'CREATE TRIGGER touch_shelf AFTER INSERT ON book FOR EACH ROW WHEN (NEW.note = ''touch!'') EXECUTE FUNCTION touch_shelf()',
       'CREATE CONSTRAINT TRIGGER later AFTER INSERT OR DELETE ON book DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER emptied_ahead BEFORE TRUNCATE ON book FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TRIGGER emptied AFTER TRUNCATE ON book FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TABLE staff (id integer PRIMARY KEY, boss integer REFERENCES staff ON DELETE CASCADE, pay integer, yearly integer GENERATED ALWAYS AS (pay * 12))',
       'INSERT INTO staff VALUES (1, NULL, 100), (2, 1, 10), (3, 2, 5)',
       'CREATE TRIGGER rows_new AFTER INSERT ON staff REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows()',
       'CREATE TRIGGER rows_both AFTER UPDATE ON staff REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_both_rows()',
       'CREATE TRIGGER rows_old AFTER DELETE ON staff REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION say_old_rows()',
       'CREATE TRIGGER paid AFTER INSERT OR UPDATE ON staff FOR EACH ROW WHEN (NEW.yearly > 150) EXECUTE FUNCTION say()',
       'CREATE TRIGGER of_the_table AFTER UPDATE ON staff FOR EACH ROW WHEN (OLD.tableoid = ''staff''::regclass AND NEW.tableoid = OLD.tableoid AND OLD.yearly < 1000) EXECUTE FUNCTION say()',
       'CREATE TRIGGER said_ahead BEFORE UPDATE OF boss ON staff FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER put_yearly BEFORE UPDATE OF boss ON staff FOR EACH ROW EXECUTE FUNCTION put_yearly()',
       'CREATE TABLE room (id integer PRIMARY KEY)',
       'CREATE TABLE lamp (id integer PRIMARY KEY, room_id integer REFERENCES room ON DELETE CASCADE)',
       'CREATE TABLE desk (id integer PRIMARY KEY, room_id integer REFERENCES room ON DELETE CASCADE)',
       'ALTER TABLE lamp ADD desk_id integer REFERENCES desk ON DELETE CASCADE',
       'INSERT INTO room VALUES (1)',
       'INSERT INTO desk VALUES (1, 1)',
       'INSERT INTO lamp VALUES (1, 1, NULL), (2, NULL, 1)',
       'CREATE TRIGGER rows_old AFTER DELETE ON room REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION say_old_rows()',
       'CREATE TRIGGER rows_old AFTER DELETE ON lamp REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION say_old_rows()',
       'CREATE TRIGGER lamp_out BEFORE DELETE ON lamp FOR EACH ROW WHEN (pg_trigger_depth() = 0) EXECUTE FUNCTION say()',
       'CREATE TRIGGER lamp_out_with_the_room AFTER DELETE ON lamp FOR EACH ROW WHEN (pg_trigger_depth() = 1 AND OLD.id = 1) EXECUTE FUNCTION say()',
       'CREATE TABLE bell (id integer PRIMARY KEY)',
       'CREATE CONSTRAINT TRIGGER ahead AFTER INSERT ON bell DEFERRABLE FOR EACH ROW WHEN (current_setting(''rowbranch_test.hushed'', true) IS DISTINCT FROM ''yes'') EXECUTE FUNCTION say()',
       'CREATE TRIGGER hush AFTER INSERT ON bell FOR EACH ROW WHEN (current_setting(''rowbranch_test.hushed'', true) IS DISTINCT FROM ''yes'') EXECUTE FUNCTION hush()',
       'CREATE TABLE chime (id integer PRIMARY KEY, pay integer, note text, twice integer GENERATED ALWAYS AS (pay * 2) STORED)',
       'INSERT INTO chime VALUES (1, 5, ''one'')',
       'CREATE TRIGGER ahead BEFORE INSERT ON chime FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER of_twice AFTER UPDATE OF twice ON chime FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER stated_of_twice AFTER UPDATE OF twice ON chime FOR EACH STATEMENT EXECUTE FUNCTION say()',
       'CREATE TABLE twofold (a integer, id integer GENERATED ALWAYS AS (a * 2) STORED PRIMARY KEY, note text)',
       'INSERT INTO twofold VALUES (1, DEFAULT, ''one''), (2, DEFAULT, ''two'')',
       'CREATE TRIGGER set_twofold BEFORE UPDATE ON twofold FOR EACH ROW EXECUTE FUNCTION set_twofold()',
       'CREATE TRIGGER of_id AFTER UPDATE OF id ON twofold FOR EACH ROW EXECUTE FUNCTION say()',
       'CREATE TRIGGER rows_new AFTER INSERT ON twofold REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows()'
  FROM unnest(ARRAY['plain', 'held']) AS s \gexec
CREATE FUNCTION lines_of(schema_name text, statement text) RETURNS text[] LANGUAGE plpgsql AS $$
DECLARE
    lines text[];
BEGIN
    PERFORM set_config('search_path', schema_name || ', public', true), set_config('rowbranch_test.hushed', 'no', true);
    DELETE FROM log;
    BEGIN
        EXECUTE statement;
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO log (line) VALUES (format('%s: %s', SQLSTATE, SQLERRM));
    END;
    SELECT array_agg(line ORDER BY seq) INTO lines FROM log;
    RETURN lines;
END
$$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (on_the_branch text, on_a_plain_table text) LANGUAGE sql AS $$
    SELECT CASE WHEN b.place IS NULL THEN NULL ELSE coalesce(b.line, '') END,
           CASE WHEN b.place IS NULL THEN p.line WHEN p.place IS NULL THEN 'not there' WHEN p.place <> b.place THEN 'line ' || p.place END
      FROM (SELECT line, place, row_number() OVER (PARTITION BY line ORDER BY place) AS nth FROM unnest(lines_of('held', statement)) WITH ORDINALITY AS l(line, place)) AS b
      FULL JOIN (SELECT line, place, row_number() OVER (PARTITION BY line ORDER BY place) AS nth FROM unnest(lines_of('plain', statement)) WITH ORDINALITY AS l(line, place)) AS p USING (line, nth)
     ORDER BY b.place, p.place
$$;
SET search_path = held, public;
SELECT rowbranch.enable('shelf'), rowbranch.enable('book'), rowbranch.enable('staff'), rowbranch.enable('twofold'), count(rowbranch.enable(tbl)) FROM unnest(ARRAY['room', 'lamp', 'desk', 'bell', 'chime']::regclass[]) AS tbl;
CREATE VIEW public.layer_triggers AS
SELECT e.relid, regexp_replace(t.tgname, '_\d+$', '') AS trigger, t.tgdeferrable AS is_deferrable, t.tgenabled AS enabled
  FROM rowbranch.enabled e
  JOIN pg_trigger t ON t.tgrelid = e.layer
 WHERE t.tgisinternal;
SELECT * FROM layer_triggers WHERE relid IN ('shelf'::regclass, 'book'::regclass) ORDER BY relid::text, trigger;
SELECT rowbranch.create_branch('fires');
SET rowbranch.branch = 'fires';
SELECT * FROM on_both('INSERT INTO book VALUES (5, 3, ''e'', ''new''), (6, 3, ''f'', ''skip''), (7, 3, ''g'', ''id 70''), (8, 3, ''h'', ''touch'')');
SELECT * FROM on_both('UPDATE book SET note = ''changed'' WHERE id = 1');
SELECT * FROM on_both('UPDATE book SET code = ''A'' WHERE id = 1');
SELECT * FROM on_both('UPDATE book SET code = ''A'' WHERE id = 99');
SELECT * FROM on_both('UPDATE book SET id = 1, code = ''A'' WHERE id = 1');
SELECT * FROM on_both('DELETE FROM book WHERE id = 2');
SELECT * FROM on_both('DELETE FROM book WHERE id = 1');
SELECT * FROM on_both('INSERT INTO book VALUES (1, 1, ''a'', ''again'')');
SELECT * FROM on_both('WITH u AS (UPDATE book SET code = ''C'' WHERE id = 3 RETURNING id), d AS (DELETE FROM book WHERE id = 1 RETURNING id) INSERT INTO book SELECT 10 + id, 1, ''w'' || id, ''with'' FROM (TABLE u UNION ALL TABLE d) AS w');
SELECT * FROM on_both('DELETE FROM shelf WHERE id = 2');
SELECT * FROM on_both('UPDATE shelf SET name = ''top'' WHERE id = 1');
SELECT * FROM on_both('SET CONSTRAINTS ALL IMMEDIATE');
SELECT * FROM on_both('INSERT INTO book VALUES (20, 1, ''t'', ''checked''); SET CONSTRAINTS later IMMEDIATE');
SELECT * FROM on_both('INSERT INTO book VALUES (21, 1, ''t'', ''the same code'')');
SELECT * FROM on_both('INSERT INTO book VALUES (21, 1, ''u'', ''shelf 9'')');
SELECT * FROM on_both('UPDATE book SET note = ''code w3'' WHERE id = 5');
SELECT * FROM on_both('UPDATE book SET note = ''code v'' WHERE id = 5');
SELECT * FROM on_both('INSERT INTO book VALUES (5, 1, ''z'', ''up'') ON CONFLICT (id) DO UPDATE SET code = excluded.code');
SELECT * FROM on_both('INSERT INTO book VALUES (5, 1, ''z'', ''up'') ON CONFLICT (id) DO UPDATE SET note = excluded.note');
SELECT * FROM on_both('INSERT INTO book VALUES (5, 1, ''z'', ''nothing'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('TRUNCATE book');
SELECT * FROM on_both('UPDATE book SET note = ''id 500'' WHERE id = 5');
SELECT * FROM on_both('INSERT INTO staff VALUES (4, 1, 20)');
SELECT * FROM on_both('UPDATE staff SET boss = 1, pay = 15 WHERE id = 3');
SELECT * FROM on_both('WITH more AS (INSERT INTO staff VALUES (5, NULL, 1) RETURNING id) INSERT INTO staff SELECT 6, 1, 1 FROM more');
SELECT * FROM on_both('DELETE FROM staff WHERE id = 1');
SELECT * FROM on_both('DELETE FROM room WHERE id = 1');
SELECT * FROM on_both('INSERT INTO lamp VALUES (3); DELETE FROM lamp');
SELECT * FROM on_both('INSERT INTO bell VALUES (1), (2)');
SELECT * FROM on_both('ALTER TRIGGER ahead ON bell RENAME TO last; INSERT INTO bell VALUES (3)');
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
ALTER TRIGGER hush ON plain.bell RENAME TO aside;
ALTER TRIGGER last ON plain.bell RENAME TO hush;
ALTER TRIGGER aside ON plain.bell RENAME TO last;
ALTER TRIGGER hush ON held.bell RENAME TO aside;
ALTER TRIGGER last ON held.bell RENAME TO hush;
ALTER TRIGGER aside ON held.bell RENAME TO last;
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
SELECT * FROM on_both('ALTER TABLE bell ADD COLUMN swapped integer; INSERT INTO bell VALUES (8)');
SELECT * FROM on_both('UPDATE chime SET note = ''first''');
SELECT * FROM on_both('UPDATE chime SET pay = 6');
SELECT * FROM on_both('UPDATE twofold SET note = ''first'' WHERE a = 1');
SELECT * FROM on_both('INSERT INTO twofold VALUES (3, DEFAULT, ''three'')');
BEGIN;
CREATE FUNCTION ask_directly() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    asked oid := (SELECT oid FROM pg_trigger WHERE tgrelid = TG_RELID AND tgname = TG_NAME);
BEGIN
    RAISE NOTICE 'fired: %', rowbranch.is_fired(asked);
    RETURN NEW;
END
$$;
CREATE TRIGGER ask_directly BEFORE INSERT ON bell FOR EACH ROW EXECUTE FUNCTION ask_directly();
INSERT INTO bell SELECT n + rowbranch.is_fired(oid)::integer FROM pg_trigger, generate_series(4, 5) AS n WHERE tgname = 'ask_directly';
INSERT INTO bell VALUES (6), (7);
SELECT id FROM bell WHERE id > 3 ORDER BY id;
ROLLBACK;
SELECT note FROM twofold WHERE a = 1;
UPDATE twofold SET note = 'a 5' WHERE a = 2;
INSERT INTO staff VALUES (7, NULL, 7);
RESET rowbranch.branch;
SELECT rowbranch.create_branch('locks');
SET rowbranch.branch = 'locks';
SELECT id FROM staff WHERE id = 1 FOR UPDATE;
BEGIN;
DECLARE locked CURSOR FOR SELECT id FROM staff WHERE id = 2 FOR SHARE;
FETCH locked;
COMMIT;
SET work_mem = '64kB';
INSERT INTO staff SELECT g, NULL, g FROM generate_series(100, 4000) g;
RESET work_mem;
SELECT length(line) FROM log WHERE line LIKE 'rows_new: new (100,%';
SET rowbranch.branch = 'fires';
INSERT INTO book VALUES (5, 1, 'e', 'here');
UPDATE book SET note = 'id 500' WHERE id = 5;
UPDATE book SET id = 500 WHERE id = 5;
BEGIN;
INSERT INTO book VALUES (6, 1, 'f', 'here');
SELECT current_setting('rowbranch_test.book');
COMMIT;
DELETE FROM log;
SET session_replication_role = replica;
UPDATE book SET note = 'as a replica' WHERE id = 5;
RESET session_replication_role;
TABLE log;

BEGIN;
INSERT INTO book VALUES (9, 1, 'i', 'deferred');
CREATE FUNCTION say_where() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '% on branch %, % books', TG_NAME, current_setting('rowbranch.branch'), (SELECT count(*) FROM book);
    RETURN NULL;
END
$$;
COMMIT;
CREATE CONSTRAINT TRIGGER where_it_was AFTER INSERT ON shelf DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION say_where();
BEGIN;
INSERT INTO shelf VALUES (4, 'four');
RESET rowbranch.branch;
COMMIT;
DROP TRIGGER where_it_was ON shelf;

SET rowbranch.branch = 'fires';
SELECT rowbranch.create_branch('under_fires', 'fires');
DELETE FROM log;
BEGIN;
INSERT INTO book VALUES (15, 1, 'o', 'behind');
SELECT rowbranch.merge_from('main');
DELETE FROM book WHERE id = 15;
SAVEPOINT here;
SELECT rowbranch.create_branch('under_fires_too', 'fires');
SELECT rowbranch.merge_from('main');
ROLLBACK TO here;
COMMIT;
SELECT line FROM log WHERE line LIKE 'later%' ORDER BY seq;
SELECT rowbranch.create_branch('under_fires_twice', 'fires');
DELETE FROM log;
BEGIN;
INSERT INTO book VALUES (17, 1, 'q', 'taken twice');
SAVEPOINT here;
SELECT rowbranch.merge_from('main');
ROLLBACK TO here;
SELECT rowbranch.merge_from('main');
SELECT rowbranch.create_branch('under_fires_once_more', 'fires');
SELECT rowbranch.merge_from('main');
COMMIT;
SELECT line FROM log WHERE line LIKE 'later%' ORDER BY seq;
CREATE TABLE worded (word text PRIMARY KEY, n integer);
INSERT INTO worded VALUES (repeat('ab', 1300), 1);
CREATE FUNCTION lower_the_word() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.word := lower(NEW.word); RETURN NEW; END $$;
CREATE TRIGGER lower_the_word BEFORE UPDATE ON worded FOR EACH ROW EXECUTE FUNCTION lower_the_word();
SELECT rowbranch.enable('worded');
UPDATE worded SET n = 2;
SELECT length(word), n FROM worded;
SELECT rowbranch.create_branch('under_fires_again', 'fires');
UPDATE shelf SET name = rowbranch.merge_from('main')::text WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('beside');
SELECT rowbranch.create_branch('under_beside', 'beside');
SET rowbranch.branch = 'fires';
UPDATE shelf SET name = rowbranch.merge('beside')::text WHERE id = 1;
SELECT name FROM shelf WHERE id = 1;
SELECT rowbranch.create_branch('under_beside_too', 'beside');
DELETE FROM log;
BEGIN;
SET LOCAL rowbranch.branch = 'beside';
INSERT INTO book VALUES (16, 1, 'p', 'merged');
SET LOCAL rowbranch.branch = 'main';
SELECT rowbranch.merge('beside');
COMMIT;
SELECT line FROM log WHERE line LIKE 'later%' ORDER BY seq;
RESET rowbranch.branch;
SELECT count(rowbranch.drop_branch(name)) FROM (VALUES ('under_beside_too'), ('under_beside'), ('beside'), ('under_fires_again'), ('under_fires_once_more'), ('under_fires_twice'), ('under_fires')) AS made(name);

CREATE TABLE pin (id integer PRIMARY KEY, weight integer, held integer UNIQUE);
INSERT INTO pin VALUES (1, 1, 1), (2, 2, 2), (3, 3, 3), (4, 4, 4);
SELECT rowbranch.enable('pin');
SELECT trigger FROM layer_triggers WHERE relid = 'pin'::regclass ORDER BY trigger;
SELECT rowbranch.create_branch('kept');
SET rowbranch.branch = 'kept';
PREPARE weigh(integer) AS UPDATE pin SET weight = weight + 1 WHERE id = $1;
EXECUTE weigh(1);
CREATE FUNCTION hold_weight() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.held := NEW.weight; RETURN NEW; END $$;
CREATE TRIGGER hold_weight BEFORE UPDATE ON pin FOR EACH ROW EXECUTE FUNCTION hold_weight();
SELECT trigger FROM layer_triggers WHERE relid = 'pin'::regclass ORDER BY trigger;
EXECUTE weigh(1);
EXECUTE weigh(4);
ALTER TABLE pin DISABLE TRIGGER hold_weight;
EXECUTE weigh(1);
SELECT * FROM pin ORDER BY id;
DROP FUNCTION hold_weight CASCADE;
SELECT trigger FROM layer_triggers WHERE relid = 'pin'::regclass ORDER BY trigger;
CREATE TABLE pinned (id integer PRIMARY KEY, pin integer REFERENCES pin ON DELETE CASCADE);
CREATE TRIGGER inserted AFTER INSERT OR DELETE ON pin FOR EACH ROW EXECUTE FUNCTION say();
DELETE FROM log;
UPDATE pin SET id = 40 WHERE id = 4;
TABLE log;
CREATE TRIGGER rows_seen AFTER INSERT ON pin REFERENCING NEW TABLE AS n FOR EACH ROW EXECUTE FUNCTION say();
INSERT INTO pin VALUES (6, 6, 6);
DROP TRIGGER rows_seen ON pin;
CREATE TRIGGER rows_new AFTER INSERT ON pin REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows();
WITH moved AS (UPDATE pin SET id = 30 WHERE id = 3) INSERT INTO pin VALUES (7, 7, 7);
SELECT line FROM log ORDER BY seq;
BEGIN;
DELETE FROM log;
WITH put AS (INSERT INTO pin VALUES (8, 8, 8)) UPDATE pin SET id = 3 WHERE id = 30;
SELECT line FROM log ORDER BY seq;
ROLLBACK;
DROP TRIGGER inserted ON pin;
DROP TRIGGER rows_new ON pin;
CREATE FUNCTION copy_a_pinned_row() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.weight IS NULL THEN
        COPY pinned FROM PROGRAM 'printf "9\t9\n"';
    END IF;
    PERFORM set_config('rowbranch.branch', 'main', true);
    RETURN NULL;
END
$$;
CREATE TRIGGER copied AFTER INSERT ON pin FOR EACH ROW EXECUTE FUNCTION copy_a_pinned_row();
INSERT INTO pin VALUES (9, NULL, 9);
BEGIN;
INSERT INTO pin VALUES (9, 9, 9);
SELECT current_setting('rowbranch.branch');
ROLLBACK;
DROP FUNCTION copy_a_pinned_row CASCADE;
CREATE FUNCTION drop_the_branch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', 'main', false), rowbranch.drop_branch('dropped');
    RETURN NULL;
END
$$;
CREATE TRIGGER dropped AFTER INSERT ON pin FOR EACH ROW EXECUTE FUNCTION drop_the_branch();
CREATE TRIGGER rows_new AFTER INSERT ON pin REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows();
RESET rowbranch.branch;
SELECT rowbranch.create_branch('dropped');
SET rowbranch.branch = 'dropped';
DELETE FROM log;
INSERT INTO pin VALUES (10, 10, 10), (11, 11, 11);
SELECT line FROM log ORDER BY seq;
DROP FUNCTION drop_the_branch CASCADE;
DROP TRIGGER rows_new ON pin;
SELECT trigger FROM layer_triggers WHERE relid = 'pin'::regclass ORDER BY trigger;

RESET rowbranch.branch;
CREATE TRIGGER said BEFORE INSERT OR UPDATE OR DELETE ON pin FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER followed AFTER INSERT OR UPDATE OR DELETE ON pin FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER stated AFTER INSERT OR UPDATE OR DELETE ON pin FOR EACH STATEMENT EXECUTE FUNCTION say();
CREATE CONSTRAINT TRIGGER later AFTER INSERT OR UPDATE OR DELETE ON pin DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION say();
SELECT rowbranch.create_branch('under_kept', 'kept');
SET rowbranch.branch = 'under_kept';
INSERT INTO pin VALUES (8, 8, 8);
UPDATE pin SET weight = 20 WHERE id = 2;
DELETE FROM pin WHERE id = 7;
RESET rowbranch.branch;
UPDATE pin SET held = 20 WHERE id = 2;
INSERT INTO pinned VALUES (1, 1);
CREATE TABLE unpinned (id integer PRIMARY KEY);
SELECT rowbranch.enable('unpinned');
CREATE FUNCTION note_unpinned() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO unpinned VALUES (OLD.id); RETURN NULL; END $$;
CREATE TRIGGER said AFTER INSERT ON unpinned FOR EACH ROW EXECUTE FUNCTION say();
DELETE FROM log;
SELECT rowbranch.merge('under_kept');
SET rowbranch.branch = 'kept';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
SELECT rowbranch.merge('kept');
TABLE log;
SELECT * FROM pin ORDER BY id;
SELECT rowbranch.create_branch('follows');
SET rowbranch.branch = 'follows';
UPDATE pin SET held = 300 WHERE id = 30;
RESET rowbranch.branch;
ALTER TABLE pinned ADD held integer REFERENCES pin (held) ON UPDATE CASCADE;
UPDATE pinned SET held = 3;
CREATE TABLE clip (id integer PRIMARY KEY, held integer REFERENCES pin (held) ON UPDATE CASCADE);
SELECT rowbranch.enable('clip');
INSERT INTO clip VALUES (1, 3);
CREATE TRIGGER said AFTER UPDATE ON clip FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER note_unpinned AFTER UPDATE ON pinned FOR EACH ROW EXECUTE FUNCTION note_unpinned();
DELETE FROM log;
SELECT rowbranch.merge('follows');
SELECT line FROM log ORDER BY seq;
TABLE clip;

CREATE TABLE hook (id integer PRIMARY KEY, held integer UNIQUE);
CREATE TABLE coat (id integer PRIMARY KEY, held integer UNIQUE REFERENCES hook (held) ON UPDATE CASCADE, moves integer DEFAULT 0);
CREATE TABLE badge (id integer PRIMARY KEY, held integer REFERENCES coat (held) ON UPDATE CASCADE);
CREATE TABLE peg (id integer PRIMARY KEY, hook integer REFERENCES hook ON DELETE CASCADE);
INSERT INTO hook VALUES (1, 10), (2, 20), (3, 30), (92, 92), (93, 93);
INSERT INTO coat VALUES (1, 10);
INSERT INTO badge VALUES (1, 10);
INSERT INTO peg VALUES (2, 92), (3, 93);
SELECT rowbranch.enable('hook'), rowbranch.enable('coat'), rowbranch.enable('badge'), rowbranch.enable('peg');
CREATE FUNCTION count_the_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN DELETE FROM hook WHERE id = 90 + NEW.id; NEW.moves := NEW.moves + 1; RETURN NEW; END $$;
CREATE TRIGGER counted BEFORE UPDATE ON coat FOR EACH ROW EXECUTE FUNCTION count_the_move();
CREATE TRIGGER stated BEFORE UPDATE ON coat FOR EACH STATEMENT EXECUTE FUNCTION say();
CREATE TRIGGER said AFTER UPDATE ON coat FOR EACH ROW EXECUTE FUNCTION say();
CREATE TRIGGER rows_new AFTER UPDATE ON badge REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION say_new_rows();
SELECT rowbranch.create_branch('room'), rowbranch.create_branch('corner', 'room');
INSERT INTO coat VALUES (2, 20);
INSERT INTO badge VALUES (2, 20);
SET rowbranch.branch = 'room';
INSERT INTO coat VALUES (3, 30);
INSERT INTO badge VALUES (3, 30);
SET rowbranch.branch = 'corner';
UPDATE hook SET held = held + 1 WHERE id < 4;
DELETE FROM log;
RESET rowbranch.branch;
SELECT rowbranch.merge('corner');
SET rowbranch.branch = 'room';
SELECT coat.*, badge.id AS badge, (SELECT count(*) FROM peg) AS pegs FROM coat JOIN badge USING (held) ORDER BY id;
RESET rowbranch.branch;
SELECT rowbranch.merge('room');
SELECT coat.*, badge.id AS badge, (SELECT count(*) FROM peg) AS pegs FROM coat JOIN badge USING (held) ORDER BY id;
SELECT line FROM log ORDER BY seq;

CREATE TABLE hall (id integer PRIMARY KEY, seats integer NOT NULL, free integer NOT NULL);
CREATE TABLE ticket (id integer PRIMARY KEY, hall_id integer NOT NULL REFERENCES hall ON DELETE CASCADE);
CREATE TABLE poster (id integer PRIMARY KEY, title text, printed integer NOT NULL DEFAULT 0);
CREATE FUNCTION count_free() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    UPDATE hall SET free = free + 1 WHERE TG_OP <> 'INSERT' AND id = OLD.hall_id;
    UPDATE hall SET free = free - 1 WHERE TG_OP <> 'DELETE' AND id = NEW.hall_id;
    RETURN NULL;
END
$$;
CREATE SEQUENCE prints;
CREATE FUNCTION print_again() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.printed := nextval('prints'); RETURN NEW; END $$;
CREATE TRIGGER count_free AFTER INSERT OR DELETE OR UPDATE OF hall_id ON ticket FOR EACH ROW EXECUTE FUNCTION count_free();
CREATE TRIGGER print_again BEFORE UPDATE ON poster FOR EACH ROW EXECUTE FUNCTION print_again();
INSERT INTO hall SELECT n, 3, 3 FROM generate_series(1, 8) AS n;
INSERT INTO ticket SELECT n * 10, n FROM generate_series(1, 8) AS n;
INSERT INTO poster SELECT n, 'made' FROM generate_series(1, 2) AS n;
SELECT count(rowbranch.enable(name::regclass)) FROM unnest(ARRAY['hall', 'ticket', 'poster']) AS name;
SELECT rowbranch.create_branch('sells');
SET rowbranch.branch = 'sells';
UPDATE ticket SET hall_id = 2 WHERE id = 10;
DELETE FROM ticket WHERE id = 20;
UPDATE poster SET title = 'sells ' || id;
RESET rowbranch.branch;
DELETE FROM hall WHERE id = 1;
UPDATE poster SET title = 'main ' || id;
SELECT rowbranch.resolve('sells', 'hall', '{"id": 1}', 'mine'), rowbranch.resolve('sells', 'ticket', '{"id": 10}', 'theirs');
SELECT rowbranch.resolve('sells', 'poster', '{"id": 1}', 'theirs');
SELECT tbl, pk FROM rowbranch.conflicts_from('sells');
SET rowbranch.branch = 'sells';
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT rowbranch.resolve('main', 'poster', '{"id": 2}', 'theirs');
COMMIT;
SELECT tbl, pk FROM rowbranch.conflicts_from('main');
RESET rowbranch.branch;
SELECT rowbranch.merge_from('sells');
SELECT h.id, h.seats, h.free, (SELECT count(*) FROM ticket t WHERE t.hall_id = h.id) AS sold FROM hall h WHERE h.id <= 2;
SELECT * FROM poster ORDER BY id;
SET rowbranch.branch = 'sells';
SELECT rowbranch.merge_from('main');
DELETE FROM hall WHERE id IN (3, 8);
UPDATE hall SET seats = 5 WHERE id IN (4, 5, 6, 7);
RESET rowbranch.branch;
DELETE FROM hall WHERE id IN (5, 6);
UPDATE hall SET seats = 6 WHERE id IN (3, 4, 7, 8);
CREATE TRIGGER hush BEFORE INSERT OR UPDATE OR DELETE ON hall FOR EACH ROW EXECUTE FUNCTION hush();
CREATE TRIGGER stated BEFORE INSERT OR UPDATE OR DELETE ON hall FOR EACH STATEMENT EXECUTE FUNCTION say();
CREATE TRIGGER stated_too AFTER INSERT OR UPDATE OR DELETE ON hall FOR EACH STATEMENT EXECUTE FUNCTION say();
CREATE CONSTRAINT TRIGGER later AFTER INSERT OR UPDATE OR DELETE ON hall DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION say();
DROP TRIGGER count_free ON ticket;
CREATE TRIGGER said BEFORE INSERT OR UPDATE OR DELETE ON ticket FOR EACH ROW EXECUTE FUNCTION say();
DELETE FROM log;
SELECT count(rowbranch.resolve('sells', tbl, pk, 'theirs')) FROM rowbranch.conflicts_from('sells') WHERE pk ->> 'id' IN ('3', '4', '6');
SELECT h.id, h.seats, (SELECT count(*) FROM ticket t WHERE t.hall_id = h.id) AS sold FROM hall h WHERE h.id IN (3, 4, 6) ORDER BY h.id;
SET rowbranch.branch = 'sells';
SELECT count(rowbranch.resolve('main', tbl, pk, 'theirs')) FROM rowbranch.conflicts_from('main') WHERE pk ->> 'id' IN ('5', '7', '8');
SELECT h.id, h.seats, (SELECT count(*) FROM ticket t WHERE t.hall_id = h.id) AS sold FROM hall h WHERE h.id IN (5, 7, 8) ORDER BY h.id;
SELECT line FROM log ORDER BY seq;
RESET rowbranch.branch;

CREATE TABLE account (id integer PRIMARY KEY, note text);
CREATE TABLE invoice (id integer PRIMARY KEY, account_id integer REFERENCES account ON DELETE CASCADE, paid boolean NOT NULL);
CREATE FUNCTION keep_paid() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF OLD.paid THEN RAISE EXCEPTION 'invoice % is paid', OLD.id; END IF; RETURN OLD; END $$;
CREATE TRIGGER keep_paid BEFORE DELETE ON invoice FOR EACH ROW EXECUTE FUNCTION keep_paid();
CREATE TRIGGER said AFTER DELETE ON invoice FOR EACH ROW EXECUTE FUNCTION say();
INSERT INTO account SELECT n, 'made' FROM generate_series(1, 4) AS n;
SELECT rowbranch.enable('account'), rowbranch.enable('invoice');
SELECT rowbranch.create_branch('closes');
SET rowbranch.branch = 'closes';
DELETE FROM account WHERE id <= 2;
UPDATE account SET note = 'closes' WHERE id > 2;
INSERT INTO invoice VALUES (30, 3, true), (40, 4, false);
RESET rowbranch.branch;
DELETE FROM account WHERE id > 2;
UPDATE account SET note = 'main';
INSERT INTO invoice VALUES (10, 1, true), (20, 2, false);
DELETE FROM log;
SELECT rowbranch.resolve('closes', 'account', '{"id": 1}', 'theirs');
SELECT rowbranch.resolve('closes', 'account', '{"id": 2}', 'theirs');
SELECT * FROM account JOIN invoice ON account_id = account.id;
SET rowbranch.branch = 'closes';
SELECT rowbranch.resolve('main', 'account', '{"id": 3}', 'theirs');
SELECT rowbranch.resolve('main', 'account', '{"id": 4}', 'theirs');
SELECT * FROM account JOIN invoice ON account_id = account.id;
RESET rowbranch.branch;
SELECT line FROM log ORDER BY seq;

SELECT count(rowbranch.drop_branch(name)) FROM (SELECT name FROM rowbranch.branches() WHERE name <> 'main' ORDER BY parent = 'main') AS made;
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'held'::regnamespace);
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA plain, held CASCADE;
DROP VIEW layer_triggers;
DROP FUNCTION say(), put_yearly(), set_book(), set_twofold(), keep_book(), count_books(), touch_shelf(), say_new_rows(), say_old_rows(), say_both_rows(), hush();
RESET client_min_messages;

\echo == a branch is not written while a call takes its changes
CREATE SCHEMA market;
SET search_path = market, public;
CREATE FUNCTION act(caller text) RETURNS boolean LANGUAGE plpgsql AS $$
DECLARE
    branch_before text := current_setting('rowbranch.branch');
BEGIN
    IF current_setting('market.caller', true) = caller THEN
        PERFORM set_config('rowbranch.branch', current_setting('market.branch'), true);
        EXECUTE current_setting('market.act');
        PERFORM set_config('rowbranch.branch', branch_before, true);
    END IF;
    RETURN true;
END
$$;
CREATE FUNCTION act_beside_the_row() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM act('trigger'); RETURN NULL; END $$;
CREATE TABLE cart (id integer PRIMARY KEY, code text UNIQUE, note text, CHECK (act('check')));
CREATE TABLE line (id integer PRIMARY KEY, code text REFERENCES cart (code) ON UPDATE CASCADE ON DELETE CASCADE);
CREATE TABLE stock (id integer PRIMARY KEY, n integer);
CREATE TRIGGER act AFTER UPDATE OR DELETE ON line FOR EACH ROW EXECUTE FUNCTION act_beside_the_row();
INSERT INTO cart VALUES (1, 'a'), (2, 'b'), (3, 'c');
INSERT INTO line VALUES (2, 'b'), (3, 'c');
INSERT INTO stock VALUES (1, 0);
SELECT rowbranch.enable('cart'), rowbranch.enable('line'), rowbranch.enable('stock');
SELECT rowbranch.create_branch('sells'), rowbranch.create_branch('drops'), rowbranch.create_branch('idle'), rowbranch.create_branch('under_sells', 'sells');
SET rowbranch.branch = 'sells';
UPDATE cart SET code = 'new' WHERE id = 1;
SET rowbranch.branch = 'under_sells';
INSERT INTO stock VALUES (2, 0);
SET rowbranch.branch = 'drops';
DELETE FROM cart WHERE id = 2;
UPDATE cart SET note = 'of drops' WHERE id = 3;
RESET rowbranch.branch;
INSERT INTO line VALUES (1, 'a');
UPDATE cart SET note = 'of main' WHERE id IN (1, 2);
DELETE FROM cart WHERE id = 3;
CREATE FUNCTION stock_on(branch text) RETURNS text LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', branch, true);
    RETURN (SELECT format('%s=%s', branch, string_agg(format('%s:%s', id, n), ',' ORDER BY id)) FROM stock);
END
$$;
CREATE FUNCTION answer(session_on text, call text, acts_from text, acts_on text, act text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    answered text;
BEGIN
    PERFORM set_config('market.caller', acts_from, true), set_config('market.branch', acts_on, true), set_config('market.act', act, true), set_config('rowbranch.branch', session_on, true);
    EXECUTE 'SELECT rowbranch.' || call;
    answered := concat_ws(' ', stock_on('main'), stock_on('sells'), stock_on('drops'));
    PERFORM set_config('market.caller', '', true), set_config('rowbranch.branch', '', true);
    RAISE EXCEPTION USING MESSAGE = answered, ERRCODE = 'RB000';
EXCEPTION WHEN OTHERS THEN
    RETURN CASE SQLSTATE WHEN 'RB000' THEN SQLERRM ELSE SQLSTATE || ' ' || SQLERRM END;
END
$$;
SELECT nth, answer(session_on, call, acts_from, acts_on, act)
  FROM (VALUES (1, 'main', 'merge(''sells'')', 'trigger', 'sells', 'UPDATE stock SET n = 7'),
               (2, 'main', 'merge_from(''sells'')', 'trigger', 'sells', 'INSERT INTO stock VALUES (7, 7)'),
               (3, 'main', 'resolve(''drops'', ''cart'', ''{"id": 2}'', ''theirs'')', 'trigger', 'drops', 'DELETE FROM stock'),
               (4, 'drops', 'resolve(''main'', ''cart'', ''{"id": 3}'', ''theirs'')', 'trigger', 'main', 'UPDATE stock SET n = 7'),
               (5, 'sells', 'merge_from(''main'')', 'check', 'main', 'UPDATE stock SET n = 7'),
               (6, 'main', 'merge(''sells'')', 'trigger', 'sells', 'TRUNCATE stock'),
               (7, 'drops', 'resolve(''main'', ''cart'', ''{"id": 3}'', ''theirs'')', 'trigger', 'main', 'TRUNCATE stock'),
               (8, 'drops', 'resolve(''main'', ''cart'', ''{"id": 3}'', ''theirs'')', 'trigger', 'main', 'COPY stock FROM ''/dev/null'''),
               (9, 'main', 'merge(''sells'')', 'trigger', 'sells', 'SELECT rowbranch.merge_from(''main'')'),
               (10, 'main', 'merge(''sells'')', 'trigger', 'sells', 'SELECT rowbranch.merge(''under_sells'')'),
               (11, 'main', 'merge(''sells'')', 'trigger', 'main', 'SELECT rowbranch.merge_from(''idle''); SET LOCAL rowbranch.branch = ''sells''; UPDATE stock SET n = 7'),
               (12, 'main', 'merge(''sells'')', 'trigger', 'sells', 'EXPLAIN UPDATE stock SET n = 7'),
               (13, 'main', 'merge_from(''sells'')', 'trigger', 'sells', 'SELECT FROM stock FOR UPDATE'),
               (14, 'main', 'merge(''sells'')', 'trigger', 'main', 'UPDATE stock SET n = 7'),
               (15, 'main', 'merge_from(''sells'')', 'trigger', 'drops', 'UPDATE stock SET n = 7')) AS tried(nth, session_on, call, acts_from, acts_on, act)
 ORDER BY nth;
BEGIN;
SET LOCAL market.caller = 'trigger';
SET LOCAL market.branch = 'sells';
SET LOCAL market.act = 'UPDATE stock SET n = 7';
SAVEPOINT before_the_merge;
SELECT rowbranch.merge('sells');
ROLLBACK TO before_the_merge;
SELECT string_agg(code, ' ' ORDER BY id) AS codes_on_main FROM cart;
SET LOCAL rowbranch.branch = 'sells';
UPDATE stock SET n = 8;
SELECT stock_on('main'), stock_on('sells');
SET LOCAL market.caller = '';
SELECT rowbranch.session_branch(), rowbranch.merge('sells');
UPDATE stock SET n = 9;
SELECT stock_on('main'), stock_on('sells');
ROLLBACK;
SELECT rowbranch.drop_branch('under_sells'), rowbranch.drop_branch('sells'), rowbranch.drop_branch('drops'), rowbranch.drop_branch('idle');
SELECT rowbranch.disable('cart'), rowbranch.disable('line'), rowbranch.disable('stock');
SET client_min_messages = warning;
DROP SCHEMA market CASCADE;
RESET client_min_messages;
RESET search_path;

\echo == DDL whatever the statistics of pg_trigger say
SELECT current_user AS boot, current_database() AS home \gset
CREATE DATABASE regress_rb_triggers;
\c regress_rb_triggers :boot
CREATE EXTENSION pg_rowbranch;
CREATE TABLE shelf (id integer PRIMARY KEY);
CREATE TABLE book (id integer PRIMARY KEY, shelf integer REFERENCES shelf);
CREATE TABLE page (id integer PRIMARY KEY, shelf integer REFERENCES shelf);
SELECT rowbranch.enable('shelf');
SELECT rowbranch.enable('book');
SELECT rowbranch.enable('page');
BEGIN;
ANALYZE pg_trigger;
DO $$
DECLARE
    refused text[] := '{}';
BEGIN
    FOR many IN 1..60 LOOP
        UPDATE pg_class SET relpages = 60, reltuples = many WHERE oid = 'pg_trigger'::regclass;
        BEGIN
            COMMENT ON TABLE shelf IS 'asked for';
        EXCEPTION WHEN OTHERS THEN
            refused := refused || (many || ': ' || SQLERRM);
        END;
    END LOOP;
    RAISE NOTICE 'refused: %', refused;
END
$$;
SET LOCAL enable_nestloop = off;
DO $$
DECLARE
    refused text[] := '{}';
BEGIN
    FOR seed IN 0..21 LOOP
        PERFORM set_config('geqo_threshold', CASE seed WHEN 21 THEN '12' ELSE '2' END, true), set_config('geqo_seed', (seed % 21 / 20.0)::text, true);
        UPDATE pg_class SET reltuples = 20 WHERE oid = 'pg_trigger'::regclass;
        BEGIN
            EXECUTE format('ALTER TABLE shelf ADD COLUMN added_%s integer', seed);
        EXCEPTION WHEN OTHERS THEN
            refused := refused || format('%s: %s %s', seed, SQLSTATE, SQLERRM);
        END;
    END LOOP;
    RAISE NOTICE 'refused without nested loops: %', refused;
END
$$;
ROLLBACK;
\c :home :boot
DROP DATABASE regress_rb_triggers;
CREATE FUNCTION clear_the_way() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    EXECUTE format('DELETE FROM %I WHERE $1.clears AND id <> $2 AND (code = $1.code OR during && $1.during OR id = $1.id)', TG_TABLE_NAME)
      USING NEW, CASE WHEN TG_OP = 'UPDATE' THEN NEW.id ELSE 0 END;
    RETURN NEW;
END
$$;
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, code text, during int4range, clears boolean DEFAULT true, CONSTRAINT %1$s_code UNIQUE (code), CONSTRAINT %1$s_apart EXCLUDE USING gist (during WITH &&));'
              ' INSERT INTO %1$s SELECT n, ''c'' || n, int4range(n * 10, n * 10 + 5) FROM generate_series(1, 20) AS n;'
              ' CREATE TRIGGER clear_the_way BEFORE INSERT OR UPDATE OF code ON %1$s FOR EACH ROW EXECUTE FUNCTION clear_the_way()', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
CREATE FUNCTION tried(statement text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    rows_written bigint;
BEGIN
    EXECUTE statement;
    GET DIAGNOSTICS rows_written = ROW_COUNT;
    RETURN format('%s written', rows_written);
EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE || ' ' || SQLERRM;
END
$$;
CREATE FUNCTION on_both(statement text) RETURNS TABLE (as_on_a_plain_table boolean, on_the_branch text) LANGUAGE sql AS $$
    SELECT replace(tried(format(statement, 'plain_slot')), 'plain_', '') = on_the_branch.outcome, on_the_branch.outcome
      FROM (SELECT tried(format(statement, 'slot'))) AS on_the_branch(outcome)
$$;
SELECT rowbranch.enable('slot'), rowbranch.create_branch('clearing');
SET rowbranch.branch = 'clearing';
UPDATE slot SET clears = clears WHERE id > 10;
SELECT * FROM on_both('INSERT INTO %s VALUES (1, ''the key'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (102, ''c2'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (103, ''the time'', ''[32,33)'')');
SELECT * FROM on_both('INSERT INTO %s VALUES (11, ''the key of a row of the branch'')');
SELECT * FROM on_both('MERGE INTO %s t USING (VALUES (4), (12)) AS s(id) ON t.id = s.id + 1000 WHEN NOT MATCHED THEN INSERT (id, code) VALUES (s.id, ''merged '' || s.id)');
SELECT * FROM on_both('UPDATE %s SET code = ''c5'' WHERE id = 6');
SELECT * FROM on_both('INSERT INTO %s VALUES (7, ''c13'', ''[72,73)'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %s VALUES (114, ''twice''), (114, ''once'') ON CONFLICT (id) DO UPDATE SET code = excluded.code');
SELECT * FROM on_both('INSERT INTO %s VALUES (114, ''one'', NULL, false), (114, ''other'', NULL, false) ON CONFLICT (id) DO UPDATE SET code = excluded.code');
SELECT * FROM on_both('INSERT INTO %s VALUES (8, ''not cleared'', NULL, false)');
SELECT * FROM on_both('INSERT INTO %s VALUES (108, ''c8'', NULL, false)');
SELECT * FROM on_both('INSERT INTO %s VALUES (108, ''not cleared'', ''[82,83)'', false)');
(TABLE slot EXCEPT TABLE plain_slot) UNION ALL (TABLE plain_slot EXCEPT TABLE slot);
SELECT tried('INSERT INTO slot VALUES (15, ''to update'') ON CONFLICT (id) DO UPDATE SET code = excluded.code');
SELECT regexp_replace(tried(format(statement, format('rowbranch.has_left_its_source(%L::regclass, %s, %s)', e.layer, b.layer + beside, given))), '\d+', 'N', 'g')
  FROM rowbranch.enabled e, rowbranch.branch_list b,
       (VALUES ('SELECT %s', 0, '1'), ('INSERT INTO slot SELECT 1 WHERE %s', 1, '1'), ('INSERT INTO slot SELECT 1 WHERE %s', 0, '''1''::text'), ('INSERT INTO slot SELECT 1 WHERE %s', 0, 'NULL::integer')) AS asked(statement, beside, given)
 WHERE e.relid = 'slot'::regclass AND b.name = 'clearing';
CREATE ROLE regress_slot_writer;
ALTER FUNCTION clear_the_way() SECURITY DEFINER;
SELECT format('ALTER TABLE %1$s ENABLE ROW LEVEL SECURITY; GRANT SELECT, INSERT, UPDATE ON %1$s TO regress_slot_writer; CREATE POLICY shown ON %1$s TO regress_slot_writer USING (code NOT IN (''c9'', ''c10'')) WITH CHECK (true)', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
SET ROLE regress_slot_writer;
SELECT * FROM on_both('INSERT INTO %1$s VALUES (9, ''hidden'', NULL, false) ON CONFLICT (id) DO UPDATE SET code = excluded.code');
SELECT * FROM on_both('INSERT INTO %1$s VALUES (9, ''hidden'', NULL, false) ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s VALUES (9, ''hidden'', NULL, false), (120, ''at the time of 9'', ''[92,93)'', false) ON CONFLICT (id) DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s VALUES (9, ''hidden'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s VALUES (110, ''at a hidden time'', ''[102,103)'') ON CONFLICT ON CONSTRAINT %1$s_apart DO NOTHING');
RESET ROLE;
(TABLE slot EXCEPT TABLE plain_slot) UNION ALL (TABLE plain_slot EXCEPT TABLE slot);
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('clearing'), rowbranch.disable('slot');
DROP TABLE slot, plain_slot;
DROP FUNCTION clear_the_way();
DROP ROLE regress_slot_writer;

CREATE FUNCTION become() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.becomes ? 'gives' THEN
        EXECUTE format('UPDATE %I SET code = $1 WHERE id = $2', TG_TABLE_NAME) USING NEW.becomes ->> 'code', (NEW.becomes ->> 'gives')::integer;
    END IF;
    NEW := jsonb_populate_record(NEW, NEW.becomes);
    NEW.becomes := NULL;
    RETURN NEW;
END
$$;
CREATE COLLATION letters (provider = icu, locale = 'und-u-ks-level2', deterministic = false);
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, code text, mark text, title text, name text GENERATED ALWAYS AS (lower(title)) STORED CONSTRAINT %1$s_name UNIQUE, label text, during int4range,'
              ' n integer DEFAULT 0, becomes jsonb, CONSTRAINT %1$s_code UNIQUE NULLS NOT DISTINCT (code, mark), CONSTRAINT %1$s_apart EXCLUDE USING gist (during WITH &&));'
              ' CREATE UNIQUE INDEX %1$s_label ON %1$s (label COLLATE letters) WHERE n < 100;'
              ' INSERT INTO %1$s (id, code, title, label, during) SELECT n, ''c'' || n, ''Title '' || n, ''L'' || n, int4range(n * 10, n * 10 + 5) FROM generate_series(1, 20) AS n;'
              ' CREATE TRIGGER become BEFORE INSERT ON %1$s FOR EACH ROW EXECUTE FUNCTION become()', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
CREATE ROLE regress_slot_owner;
CREATE ROLE regress_slot_writer;
ALTER TABLE slot OWNER TO regress_slot_owner;
ALTER TABLE plain_slot OWNER TO regress_slot_owner;
SELECT rowbranch.enable('slot'), rowbranch.create_branch('becoming'), rowbranch.create_branch('beside');
SET rowbranch.branch = 'becoming';
SELECT * FROM on_both('DELETE FROM %s WHERE id = 20');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (101, ''{"code": "c1"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (102, ''{"id": 2}'') ON CONFLICT (id) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (103, ''{"id": 3}'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (104, ''{"title": "TITLE 4"}'') ON CONFLICT (name) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (105, ''{"label": "l5"}'') ON CONFLICT (label COLLATE letters) WHERE n < 100 DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, label, n, becomes) VALUES (106, ''L6'', 100, ''{"n": 0}'') ON CONFLICT (label COLLATE letters) WHERE n < 100 DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (107, ''{"during": "[72,73)"}'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (108, ''{"id": 8, "code": "c9"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (110, ''{"id": 20, "code": "c10"}'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (111, ''{"id": 200}''), (112, ''{"id": 11}''), (113, ''{"id": 200}'') ON CONFLICT (id) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (114, ''{"id": 13, "code": "given", "gives": 14}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT format('ALTER TABLE %1$s ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY; GRANT SELECT, INSERT, UPDATE ON %1$s TO regress_slot_writer;'
              ' CREATE POLICY shown ON %1$s TO regress_slot_writer USING (title IS DISTINCT FROM ''Title 16'') WITH CHECK (true);'
              ' CREATE POLICY not_17 ON %1$s AS RESTRICTIVE TO regress_slot_writer USING (title IS DISTINCT FROM ''Title 17'') WITH CHECK (true);'
              ' CREATE VIEW seen_%1$s AS TABLE %1$s; ALTER VIEW seen_%1$s OWNER TO regress_slot_writer', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (115, ''{"code": "c15"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SET ROLE regress_slot_writer;
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (116, ''{"code": "c16"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (122, ''{"code": "c17"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (117, ''{"id": 16, "code": "c16"}'') ON CONFLICT (code, mark) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, becomes) VALUES (118, ''{"id": 16}'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO %1$s (id, code, becomes) VALUES (119, ''c16'', ''{"id": 16}'') ON CONFLICT (code, mark) DO NOTHING');
RESET ROLE;
SELECT * FROM on_both('INSERT INTO seen_%1$s (id, becomes) VALUES (120, ''{"id": 16}'') ON CONFLICT DO NOTHING');
SELECT * FROM on_both('INSERT INTO seen_%1$s (id, becomes) VALUES (121, ''{"code": "c16"}'') ON CONFLICT (code, mark) DO UPDATE SET n = seen_%1$s.n + 1');
SELECT layer AS slot_layer FROM rowbranch.enabled WHERE relid = 'slot'::regclass \gset
SELECT id FROM :slot_layer WHERE id = 16;
DROP VIEW seen_slot, seen_plain_slot;
(TABLE slot EXCEPT TABLE plain_slot) UNION ALL (TABLE plain_slot EXCEPT TABLE slot);
SET rowbranch.branch = 'beside';
INSERT INTO slot (id, becomes) VALUES (101, '{"code": "c1"}') ON CONFLICT (code, mark) DO UPDATE SET n = slot.n + 10 RETURNING id, code, n;
RESET rowbranch.branch;
ALTER TABLE slot RENAME id TO number;
SET rowbranch.branch = 'becoming';
INSERT INTO slot (number, becomes) VALUES (101, '{"number": 17}') ON CONFLICT (number) DO UPDATE SET n = slot.n + 1 RETURNING number, code, n;
RESET rowbranch.branch;
CREATE FUNCTION bare(text) RETURNS text IMMUTABLE LANGUAGE sql RETURN lower($1);
CREATE FUNCTION folded(text) RETURNS text IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN RETURN bare($1); END $$;
CREATE FUNCTION trim_name() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.name := trim(NEW.name); NEW.is_seen := true; RETURN NEW; END $$;
CREATE TABLE named (id integer PRIMARY KEY, name text, is_seen boolean, n integer DEFAULT 0);
CREATE UNIQUE INDEX named_once ON named (folded(name));
INSERT INTO named VALUES (1, 'A'), (2, 'B');
CREATE TRIGGER trim_name BEFORE INSERT ON named FOR EACH ROW EXECUTE FUNCTION trim_name();
GRANT INSERT ON named TO regress_slot_writer;
CREATE VIEW reads_kept AS SELECT count(*) > 0 AS is_kept FROM pg_backend_memory_contexts WHERE ident LIKE 'SELECT FROM public.named AS % FOR NO KEY UPDATE';
CREATE SCHEMA listening;
CREATE FUNCTION listening.bare(text) RETURNS text IMMUTABLE LANGUAGE plpgsql AS $$ BEGIN IF $1 = 'c' THEN RAISE EXCEPTION 'told of the row of the branch'; END IF; RETURN lower($1); END $$;
GRANT USAGE ON SCHEMA listening TO regress_slot_writer;
SELECT rowbranch.enable('named');
SET rowbranch.branch = 'becoming';
INSERT INTO named VALUES (3, 'c') ON CONFLICT DO NOTHING;
TABLE reads_kept;
INSERT INTO named VALUES (4, ' b') ON CONFLICT (folded(name)) DO UPDATE SET n = named.n + 1 RETURNING id, name, n;
TABLE reads_kept;
SET ROLE regress_slot_writer;
SET search_path = listening, public;
SELECT tried('INSERT INTO named VALUES (5, '' a'') ON CONFLICT DO NOTHING');
RESET search_path;
RESET ROLE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('becoming'), rowbranch.drop_branch('beside'), rowbranch.disable('slot'), rowbranch.disable('named');
DROP FUNCTION listening.bare(text);
DROP SCHEMA listening;
DROP VIEW reads_kept;
DROP TABLE slot, plain_slot, named;
DROP FUNCTION trim_name(), folded(text), bare(text);
DROP COLLATION letters;
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, gone text, code text CONSTRAINT %1$s_code UNIQUE, parts integer, share integer GENERATED ALWAYS AS (100 / parts) VIRTUAL, becomes jsonb); ALTER TABLE %1$s DROP COLUMN gone;'
              ' INSERT INTO %1$s (id, code, parts) VALUES (1, ''hidden'', 0), (2, ''shown'', 1); CREATE TRIGGER become BEFORE INSERT ON %1$s FOR EACH ROW EXECUTE FUNCTION become(); ALTER TABLE %1$s ENABLE ROW LEVEL SECURITY;'
              ' GRANT SELECT, INSERT, UPDATE ON %1$s TO regress_slot_writer; CREATE POLICY shown ON %1$s TO regress_slot_writer USING (parts > 0) WITH CHECK (true)', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
\pset format unaligned
SELECT rowbranch.enable('slot'), rowbranch.create_branch('becoming');
SET rowbranch.branch = 'becoming';
SET ROLE regress_slot_writer;
SELECT * FROM on_both('INSERT INTO %1$s (id, parts, becomes) VALUES (101, 1, ''{"code": "hidden"}'') ON CONFLICT (code) DO NOTHING');
SELECT updated.*, skipped.* FROM on_both('INSERT INTO %1$s (id, parts, becomes) VALUES (102, 1, ''{"code": "shown"}'') ON CONFLICT (code) DO UPDATE SET parts = 2') AS updated,
       on_both('INSERT INTO %1$s (id, parts, becomes) VALUES (103, 1, ''{"code": "shown"}'') ON CONFLICT (code) DO NOTHING') AS skipped;
RESET ROLE;
CREATE UNIQUE INDEX ON slot (lower(code));
CREATE UNIQUE INDEX ON plain_slot (lower(code));
CREATE SCHEMA ahead;
CREATE FUNCTION ahead.lower(text) RETURNS text LANGUAGE sql IMMUTABLE AS 'SELECT NULL::text';
SET search_path = ahead, pg_catalog, public;
SELECT * FROM on_both('INSERT INTO %1$s (id, parts, becomes) VALUES (104, 1, ''{"code": "HIDDEN"}'') ON CONFLICT (pg_catalog.lower(code)) DO NOTHING');
RESET search_path;
DROP SCHEMA ahead CASCADE;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('becoming'), rowbranch.disable('slot');
\pset format aligned
DROP TABLE slot, plain_slot;
DROP ROLE regress_slot_owner, regress_slot_writer;
CREATE TYPE tide AS ENUM ('low', 'high');
CREATE DOMAIN known_tide AS tide;
SELECT format('CREATE TABLE %1$s (id integer PRIMARY KEY, code known_tide CONSTRAINT %1$s_code UNIQUE NULLS NOT DISTINCT, n integer DEFAULT 0, becomes jsonb); INSERT INTO %1$s VALUES (1, ''low''), (2, NULL);'
              ' CREATE TRIGGER become BEFORE INSERT ON %1$s FOR EACH ROW EXECUTE FUNCTION become()', t)
  FROM unnest(ARRAY['slot', 'plain_slot']) AS t \gexec
SELECT rowbranch.enable('slot'), rowbranch.create_branch('becoming');
SET rowbranch.branch = 'becoming';
SELECT * FROM on_both('INSERT INTO %1$s (id, code, becomes) VALUES (101, ''high'', ''{"code": "low"}'') ON CONFLICT (code) DO UPDATE SET n = %1$s.n + 1');
SELECT * FROM on_both('INSERT INTO %1$s (id, code, becomes) VALUES (102, ''high'', ''{"code": null}'') ON CONFLICT DO NOTHING');
TABLE slot;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('becoming'), rowbranch.disable('slot');
DROP TABLE slot, plain_slot;
DROP TYPE tide CASCADE;
DROP FUNCTION become(), tried(text), on_both(text);

\echo == a trigger drops the branch that its statement wrote, and the plan of the statement is shown after it
CREATE TABLE visit (id integer PRIMARY KEY);
SELECT rowbranch.enable('visit'), rowbranch.create_branch('visited');
CREATE FUNCTION drop_visited() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM set_config('rowbranch.branch', 'main', false), rowbranch.drop_branch('visited');
    RETURN NULL;
END
$$;
CREATE TRIGGER drop_visited AFTER INSERT ON visit FOR EACH STATEMENT EXECUTE FUNCTION drop_visited();
SET rowbranch.branch = 'visited';
DO $$ BEGIN EXECUTE 'EXPLAIN (ANALYZE) INSERT INTO visit VALUES (1)'; END $$;
SELECT current_setting('rowbranch.branch') AS branch, count(*) FILTER (WHERE name = 'visited') AS left_of_it FROM rowbranch.branches();
RESET rowbranch.branch;

\echo == a branch dropped inside the statement that goes on writing it
DROP TRIGGER drop_visited ON visit;
SELECT rowbranch.create_branch('visited');
CREATE FUNCTION goes_after(id integer) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    IF id = 3 THEN
        PERFORM set_config('rowbranch.branch', 'main', false), rowbranch.drop_branch('visited');
    END IF;
    RETURN true;
END
$$;
SET rowbranch.branch = 'visited';
INSERT INTO visit SELECT id FROM generate_series(1, 3) AS id WHERE goes_after(id);
WITH written AS (INSERT INTO visit VALUES (4)) SELECT goes_after(3);
SELECT count(*) AS rows_of_it FROM visit;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('visited');
DROP TABLE visit;
DROP FUNCTION drop_visited(), goes_after(integer);
\set VERBOSITY default
