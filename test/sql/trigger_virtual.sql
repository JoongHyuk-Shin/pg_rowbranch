\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);
INSERT INTO shop SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;
CREATE TABLE shop_log (n serial, ev text, old_twice int, new_twice int);
CREATE FUNCTION shop_seen() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO shop_log (ev, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, NEW.twice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO shop_log (ev, old_twice, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice, NEW.twice);
  ELSE
    INSERT INTO shop_log (ev, old_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$;
CREATE FUNCTION shop_all() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO shop_log (ev, old_twice, new_twice) SELECT 'STATEMENT', (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n);
  RETURN NULL;
END $$;
CREATE TRIGGER shop_b BEFORE INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_seen();
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_seen();
CREATE TRIGGER shop_s AFTER UPDATE ON shop REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION shop_all();
CREATE TABLE twin (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);
INSERT INTO twin SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;
CREATE TABLE twin_log (n serial, ev text, old_twice int, new_twice int);
CREATE FUNCTION twin_seen() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO twin_log (ev, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, NEW.twice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO twin_log (ev, old_twice, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice, NEW.twice);
  ELSE
    INSERT INTO twin_log (ev, old_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$;
CREATE FUNCTION twin_all() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO twin_log (ev, old_twice, new_twice) SELECT 'STATEMENT', (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n);
  RETURN NULL;
END $$;
CREATE TRIGGER twin_b BEFORE INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_seen();
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_seen();
CREATE TRIGGER twin_s AFTER UPDATE ON twin REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION twin_all();
CREATE TABLE fork (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL);
INSERT INTO fork SELECT k, k + 2, 'n' FROM generate_series(1, 60) k;
CREATE TABLE fork_log (n serial, ev text, old_twice int, new_twice int);
CREATE FUNCTION fork_seen() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO fork_log (ev, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, NEW.twice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO fork_log (ev, old_twice, new_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice, NEW.twice);
  ELSE
    INSERT INTO fork_log (ev, old_twice) VALUES (TG_WHEN || ' ' || TG_OP, OLD.twice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$;
CREATE FUNCTION fork_all() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  INSERT INTO fork_log (ev, old_twice, new_twice) SELECT 'STATEMENT', (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n);
  RETURN NULL;
END $$;
CREATE TRIGGER fork_b BEFORE INSERT OR UPDATE OR DELETE ON fork FOR EACH ROW EXECUTE FUNCTION fork_seen();
CREATE TRIGGER fork_a AFTER INSERT OR UPDATE OR DELETE ON fork FOR EACH ROW EXECUTE FUNCTION fork_seen();
CREATE TRIGGER fork_s AFTER UPDATE ON fork REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION fork_all();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
SELECT rowbranch.enable('shop');
\o
\c
SET client_min_messages = warning;
SELECT count(*) FROM rowbranch.enabled;
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (100, 7, 'i');
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (100, 7, 'i');
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
MERGE INTO twin USING (VALUES (8), (200)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
\c
SET client_min_messages = warning;
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE twin SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE shop SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
UPDATE twin SET qty = qty + 1 WHERE id = 15 RETURNING twice;
\c
SET client_min_messages = warning;
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING twice;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
DELETE FROM twin WHERE id = 16;
\c
SET client_min_messages = warning;
DELETE FROM shop WHERE id = 16;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (17, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (17, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO twin VALUES (300, 1, 'y') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
INSERT INTO shop VALUES (300, 1, 'y') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM twin_log;
\c
SET client_min_messages = warning;
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
COPY twin (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
\c
SET client_min_messages = warning;
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM twin_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT id, qty, twice FROM twin WHERE id IN (8, 14, 15, 16, 17, 100, 200, 300, 400) ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, qty, twice FROM shop WHERE id IN (8, 14, 15, 16, 17, 100, 200, 300, 400) ORDER BY id;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO fork VALUES (100, 7, 'i');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (100, 7, 'i');
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
MERGE INTO fork USING (VALUES (8), (200)) v(id) ON fork.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
WITH u AS (UPDATE fork SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
WITH u AS (UPDATE shop SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
UPDATE fork SET qty = qty + 1 WHERE id = 15 RETURNING twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING twice;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
DELETE FROM fork WHERE id = 16;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop WHERE id = 16;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO fork VALUES (17, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (17, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
INSERT INTO fork VALUES (300, 1, 'y') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
INSERT INTO shop VALUES (300, 1, 'y') ON CONFLICT (id) DO NOTHING;
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
DELETE FROM fork_log;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DELETE FROM shop_log;
\c
SET client_min_messages = warning;
COPY fork (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
\c
SET client_min_messages = warning;
SELECT ev, old_twice, new_twice FROM fork_log ORDER BY n;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT ev, old_twice, new_twice FROM shop_log ORDER BY n;
\c
SET client_min_messages = warning;
SELECT id, qty, twice FROM fork WHERE id IN (8, 14, 15, 16, 17, 100, 200, 300, 400) ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, qty, twice FROM shop WHERE id IN (8, 14, 15, 16, 17, 100, 200, 300, 400) ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_log, twin, twin_log, fork, fork_log, shop;
DROP SEQUENCE IF EXISTS shop_log_n_seq, twin_log_n_seq, fork_log_n_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_seen(), shop_all(), twin_seen(), twin_all(), fork_seen(), fork_all();
