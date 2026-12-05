\set VERBOSITY sqlstate
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop (id int PRIMARY KEY, code text, amount int);
INSERT INTO shop SELECT k, 'c' || k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE shop_source (k int PRIMARY KEY, x int);
INSERT INTO shop_source VALUES (4, 400), (5, 500), (6, 600);
CREATE FUNCTION shop_moved() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL THEN
    UPDATE shop t SET amount = s.x FROM shop_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE shop SET code = code || v WHERE id = 5;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER shop_moved AFTER UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_moved();
CREATE FUNCTION shop_set(p_k int, p_x int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE old record; v int;
BEGIN
  SELECT * INTO old FROM shop WHERE id = p_k;
  UPDATE shop t SET amount = s.x + p_x FROM shop_source s WHERE s.k = t.id AND t.id = p_k RETURNING t.amount INTO v;
  RETURN v + old.amount;
END $$;
CREATE TABLE twin (id int PRIMARY KEY, code text, amount int);
INSERT INTO twin SELECT k, 'c' || k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE twin_source (k int PRIMARY KEY, x int);
INSERT INTO twin_source VALUES (4, 400), (5, 500), (6, 600);
CREATE FUNCTION twin_moved() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL THEN
    UPDATE twin t SET amount = s.x FROM twin_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE twin SET code = code || v WHERE id = 5;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER twin_moved AFTER UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_moved();
CREATE FUNCTION twin_set(p_k int, p_x int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE old record; v int;
BEGIN
  SELECT * INTO old FROM twin WHERE id = p_k;
  UPDATE twin t SET amount = s.x + p_x FROM twin_source s WHERE s.k = t.id AND t.id = p_k RETURNING t.amount INTO v;
  RETURN v + old.amount;
END $$;
CREATE TABLE fork (id int PRIMARY KEY, code text, amount int);
INSERT INTO fork SELECT k, 'c' || k, k * 10 FROM generate_series(1, 9) k;
CREATE TABLE fork_source (k int PRIMARY KEY, x int);
INSERT INTO fork_source VALUES (4, 400), (5, 500), (6, 600);
CREATE FUNCTION fork_moved() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL THEN
    UPDATE fork t SET amount = s.x FROM fork_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE fork SET code = code || v WHERE id = 5;
  END IF;
  RETURN NULL;
END $$;
CREATE TRIGGER fork_moved AFTER UPDATE ON fork FOR EACH ROW EXECUTE FUNCTION fork_moved();
CREATE FUNCTION fork_set(p_k int, p_x int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE old record; v int;
BEGIN
  SELECT * INTO old FROM fork WHERE id = p_k;
  UPDATE fork t SET amount = s.x + p_x FROM fork_source s WHERE s.k = t.id AND t.id = p_k RETURNING t.amount INTO v;
  RETURN v + old.amount;
END $$;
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
UPDATE twin SET amount = amount + 1 WHERE id = 1 RETURNING id, amount;
\c
SET client_min_messages = warning;
UPDATE shop SET amount = amount + 1 WHERE id = 1 RETURNING id, amount;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT twin_set(6, 1);
\c
SET client_min_messages = warning;
SELECT shop_set(6, 1);
\c
SET client_min_messages = warning;
DO $$ DECLARE old record; v int; BEGIN SELECT * INTO old FROM twin WHERE id = 7; UPDATE twin SET amount = amount + old.id WHERE id = 7 RETURNING amount INTO v; RAISE NOTICE '%', v; END $$;
\c
SET client_min_messages = warning;
DO $$ DECLARE old record; v int; BEGIN SELECT * INTO old FROM shop WHERE id = 7; UPDATE shop SET amount = amount + old.id WHERE id = 7 RETURNING amount INTO v; RAISE NOTICE '%', v; END $$;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM twin ORDER BY id;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
UPDATE fork SET amount = amount + 1 WHERE id = 1 RETURNING id, amount;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop SET amount = amount + 1 WHERE id = 1 RETURNING id, amount;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM fork ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, amount FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
SELECT fork_set(6, 1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_set(6, 1);
\c
SET client_min_messages = warning;
DO $$ DECLARE old record; v int; BEGIN SELECT * INTO old FROM fork WHERE id = 7; UPDATE fork SET amount = amount + old.id WHERE id = 7 RETURNING amount INTO v; RAISE NOTICE '%', v; END $$;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
DO $$ DECLARE old record; v int; BEGIN SELECT * INTO old FROM shop WHERE id = 7; UPDATE shop SET amount = amount + old.id WHERE id = 7 RETURNING amount INTO v; RAISE NOTICE '%', v; END $$;
\c
SET client_min_messages = warning;
SELECT id, code, amount FROM fork ORDER BY id;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT id, code, amount FROM shop ORDER BY id;
\c
SET client_min_messages = warning;
DROP TABLE shop_source, twin, twin_source, fork, fork_source, shop;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_moved(), shop_set(integer,integer), twin_moved(), twin_set(integer,integer), fork_moved(), fork_set(integer,integer);
