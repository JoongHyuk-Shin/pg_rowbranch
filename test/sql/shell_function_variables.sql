\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
\o /dev/null
DROP DATABASE IF EXISTS rb_fv;
\o
\c
\o /dev/null
CREATE DATABASE rb_fv;
\o
\c rb_fv :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_terror (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_terror (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_terror_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_terror_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_terror_moved_error() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE twin_terror t SET amount = s.x FROM twin_terror_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE twin_terror SET code = code || v WHERE id = 5;
    INSERT INTO twin_terror (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER twin_terror_moved AFTER UPDATE ON twin_terror FOR EACH ROW EXECUTE FUNCTION twin_terror_moved_error();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_terror (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_terror (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_terror_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_terror_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_terror_moved_error() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE fork_terror t SET amount = s.x FROM fork_terror_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE fork_terror SET code = code || v WHERE id = 5;
    INSERT INTO fork_terror (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER fork_terror_moved AFTER UPDATE ON fork_terror FOR EACH ROW EXECUTE FUNCTION fork_terror_moved_error();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_terror (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_terror (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_terror_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_terror_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_terror_moved_error() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE shop_terror t SET amount = s.x FROM shop_terror_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE shop_terror SET code = code || v WHERE id = 5;
    INSERT INTO shop_terror (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER shop_terror_moved AFTER UPDATE ON shop_terror FOR EACH ROW EXECUTE FUNCTION shop_terror_moved_error();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_terror');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_tuse_variable (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_tuse_variable (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_tuse_variable_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_tuse_variable_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_tuse_variable_moved_use_variable() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE twin_tuse_variable t SET amount = s.x FROM twin_tuse_variable_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE twin_tuse_variable SET code = code || v WHERE id = 5;
    INSERT INTO twin_tuse_variable (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER twin_tuse_variable_moved AFTER UPDATE ON twin_tuse_variable FOR EACH ROW EXECUTE FUNCTION twin_tuse_variable_moved_use_variable();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_tuse_variable (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_tuse_variable (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_tuse_variable_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_tuse_variable_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_tuse_variable_moved_use_variable() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE fork_tuse_variable t SET amount = s.x FROM fork_tuse_variable_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE fork_tuse_variable SET code = code || v WHERE id = 5;
    INSERT INTO fork_tuse_variable (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER fork_tuse_variable_moved AFTER UPDATE ON fork_tuse_variable FOR EACH ROW EXECUTE FUNCTION fork_tuse_variable_moved_use_variable();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_tuse_variable (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_tuse_variable (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_tuse_variable_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_tuse_variable_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_tuse_variable_moved_use_variable() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE shop_tuse_variable t SET amount = s.x FROM shop_tuse_variable_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE shop_tuse_variable SET code = code || v WHERE id = 5;
    INSERT INTO shop_tuse_variable (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER shop_tuse_variable_moved AFTER UPDATE ON shop_tuse_variable FOR EACH ROW EXECUTE FUNCTION shop_tuse_variable_moved_use_variable();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_tuse_variable');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_tuse_column (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_tuse_column (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_tuse_column_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_tuse_column_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_tuse_column_moved_use_column() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE twin_tuse_column t SET amount = s.x FROM twin_tuse_column_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE twin_tuse_column SET code = code || v WHERE id = 5;
    INSERT INTO twin_tuse_column (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER twin_tuse_column_moved AFTER UPDATE ON twin_tuse_column FOR EACH ROW EXECUTE FUNCTION twin_tuse_column_moved_use_column();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_tuse_column (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_tuse_column (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_tuse_column_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_tuse_column_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_tuse_column_moved_use_column() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE fork_tuse_column t SET amount = s.x FROM fork_tuse_column_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE fork_tuse_column SET code = code || v WHERE id = 5;
    INSERT INTO fork_tuse_column (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER fork_tuse_column_moved AFTER UPDATE ON fork_tuse_column FOR EACH ROW EXECUTE FUNCTION fork_tuse_column_moved_use_column();
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_tuse_column (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_tuse_column (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_tuse_column_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_tuse_column_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_tuse_column_moved_use_column() RETURNS trigger LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE v int;
BEGIN
  IF OLD.id = 1 AND OLD.code IS NOT NULL AND OLD.amount IS NOT NULL AND NEW.twice IS NOT NULL THEN
    UPDATE shop_tuse_column t SET amount = s.x FROM shop_tuse_column_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
    UPDATE shop_tuse_column SET code = code || v WHERE id = 5;
    INSERT INTO shop_tuse_column (id, code, amount) VALUES (6, $q$c6$q$, v) ON CONFLICT (id) DO UPDATE SET amount = excluded.amount + 1;
  END IF;
  RETURN NULL;
END $f$ \;
CREATE TRIGGER shop_tuse_column_moved AFTER UPDATE ON shop_tuse_column FOR EACH ROW EXECUTE FUNCTION shop_tuse_column_moved_use_column();
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_tuse_column');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_old (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_old (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_old_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_old_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_old_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE twin_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_old t SET amount = s.x FROM twin_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_old t USING twin_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_old WHERE id = (SELECT min(id) FROM twin_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_old SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_old_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE twin_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_old t SET amount = s.x FROM twin_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_old t USING twin_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_old WHERE id = (SELECT min(id) FROM twin_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_old SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_old_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE twin_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_old t SET amount = s.x FROM twin_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_old t USING twin_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_old WHERE id = (SELECT min(id) FROM twin_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_old SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_old (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_old (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_old_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_old_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_old_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE fork_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_old t SET amount = s.x FROM fork_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_old t USING fork_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_old WHERE id = (SELECT min(id) FROM fork_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_old SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_old_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE fork_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_old t SET amount = s.x FROM fork_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_old t USING fork_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_old WHERE id = (SELECT min(id) FROM fork_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_old SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_old_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE fork_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_old t SET amount = s.x FROM fork_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_old t USING fork_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_old WHERE id = (SELECT min(id) FROM fork_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_old SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_old (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_old (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_old_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_old_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_old_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE shop_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_old t SET amount = s.x FROM shop_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_old t USING shop_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_old WHERE id = (SELECT min(id) FROM shop_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_old SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_old_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE shop_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_old t SET amount = s.x FROM shop_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_old t USING shop_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_old WHERE id = (SELECT min(id) FROM shop_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_old SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_old_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE old record; v int;
BEGIN
  IF false THEN PERFORM old.id, old.code, old.amount, old.twice, old.rb_branch, old.rb_seq, old.rb_dead, old.layer, old.seq, old.k, old.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO old;
  IF op = 1 THEN UPDATE shop_old SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_old t SET amount = s.x FROM shop_old_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_old (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_old (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_old (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_old (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_old WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_old t USING shop_old_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_old SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_old AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_old WHERE id = (SELECT min(id) FROM shop_old WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_old (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_old.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_old SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_old WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_old');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_new (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_new (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_new_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_new_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_new_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE twin_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_new t SET amount = s.x FROM twin_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_new t USING twin_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_new WHERE id = (SELECT min(id) FROM twin_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_new SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_new_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE twin_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_new t SET amount = s.x FROM twin_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_new t USING twin_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_new WHERE id = (SELECT min(id) FROM twin_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_new SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_new_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE twin_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_new t SET amount = s.x FROM twin_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_new t USING twin_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_new WHERE id = (SELECT min(id) FROM twin_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_new SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_new (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_new (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_new_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_new_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_new_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE fork_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_new t SET amount = s.x FROM fork_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_new t USING fork_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_new WHERE id = (SELECT min(id) FROM fork_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_new SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_new_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE fork_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_new t SET amount = s.x FROM fork_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_new t USING fork_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_new WHERE id = (SELECT min(id) FROM fork_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_new SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_new_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE fork_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_new t SET amount = s.x FROM fork_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_new t USING fork_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_new WHERE id = (SELECT min(id) FROM fork_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_new SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_new (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_new (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_new_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_new_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_new_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE shop_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_new t SET amount = s.x FROM shop_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_new t USING shop_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_new WHERE id = (SELECT min(id) FROM shop_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_new SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_new_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE shop_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_new t SET amount = s.x FROM shop_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_new t USING shop_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_new WHERE id = (SELECT min(id) FROM shop_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_new SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_new_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE new record; v int;
BEGIN
  IF false THEN PERFORM new.id, new.code, new.amount, new.twice, new.rb_branch, new.rb_seq, new.rb_dead, new.layer, new.seq, new.k, new.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO new;
  IF op = 1 THEN UPDATE shop_new SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_new t SET amount = s.x FROM shop_new_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_new (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_new (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_new (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_new (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_new WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_new t USING shop_new_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_new SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_new AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_new WHERE id = (SELECT min(id) FROM shop_new WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_new (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_new.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_new SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_new WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_new');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_excluded (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_excluded (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_excluded_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_excluded_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_excluded_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE twin_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_excluded t SET amount = s.x FROM twin_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_excluded t USING twin_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_excluded WHERE id = (SELECT min(id) FROM twin_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_excluded_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE twin_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_excluded t SET amount = s.x FROM twin_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_excluded t USING twin_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_excluded WHERE id = (SELECT min(id) FROM twin_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_excluded_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE twin_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_excluded t SET amount = s.x FROM twin_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_excluded t USING twin_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_excluded WHERE id = (SELECT min(id) FROM twin_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_excluded (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_excluded (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_excluded_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_excluded_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_excluded_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE fork_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_excluded t SET amount = s.x FROM fork_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_excluded t USING fork_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_excluded WHERE id = (SELECT min(id) FROM fork_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_excluded_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE fork_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_excluded t SET amount = s.x FROM fork_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_excluded t USING fork_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_excluded WHERE id = (SELECT min(id) FROM fork_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_excluded_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE fork_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_excluded t SET amount = s.x FROM fork_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_excluded t USING fork_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_excluded WHERE id = (SELECT min(id) FROM fork_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_excluded (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_excluded (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_excluded_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_excluded_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_excluded_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE shop_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_excluded t SET amount = s.x FROM shop_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_excluded t USING shop_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_excluded WHERE id = (SELECT min(id) FROM shop_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_excluded_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE shop_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_excluded t SET amount = s.x FROM shop_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_excluded t USING shop_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_excluded WHERE id = (SELECT min(id) FROM shop_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_excluded_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE excluded record; v int;
BEGIN
  IF false THEN PERFORM excluded.id, excluded.code, excluded.amount, excluded.twice, excluded.rb_branch, excluded.rb_seq, excluded.rb_dead, excluded.layer, excluded.seq, excluded.k, excluded.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO excluded;
  IF op = 1 THEN UPDATE shop_excluded SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_excluded t SET amount = s.x FROM shop_excluded_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_excluded WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_excluded t USING shop_excluded_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_excluded SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_excluded AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_excluded WHERE id = (SELECT min(id) FROM shop_excluded WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_excluded (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_excluded.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_excluded SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_excluded WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_excluded');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_seen (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_seen (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_seen_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_seen_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_seen_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE twin_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_seen t SET amount = s.x FROM twin_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_seen t USING twin_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_seen WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_seen_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE twin_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_seen t SET amount = s.x FROM twin_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_seen t USING twin_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_seen WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_seen_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE twin_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_seen t SET amount = s.x FROM twin_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_seen t USING twin_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_seen WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_seen (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_seen (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_seen_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_seen_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_seen_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE fork_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_seen t SET amount = s.x FROM fork_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_seen t USING fork_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_seen WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_seen_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE fork_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_seen t SET amount = s.x FROM fork_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_seen t USING fork_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_seen WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_seen_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE fork_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_seen t SET amount = s.x FROM fork_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_seen t USING fork_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_seen WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_seen (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_seen (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_seen_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_seen_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_seen_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE shop_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_seen t SET amount = s.x FROM shop_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_seen t USING shop_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_seen WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_seen_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE shop_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_seen t SET amount = s.x FROM shop_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_seen t USING shop_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_seen WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_seen_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_seen record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_seen.id, rowbranch_seen.code, rowbranch_seen.amount, rowbranch_seen.twice, rowbranch_seen.rb_branch, rowbranch_seen.rb_seq, rowbranch_seen.rb_dead, rowbranch_seen.layer, rowbranch_seen.seq, rowbranch_seen.k, rowbranch_seen.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_seen;
  IF op = 1 THEN UPDATE shop_rowbranch_seen SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_seen t SET amount = s.x FROM shop_rowbranch_seen_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_seen WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_seen t USING shop_rowbranch_seen_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_seen SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_seen AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_seen WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_seen (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_seen.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_seen SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_seen WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_seen');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_write_target (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_write_target (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_write_target_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_write_target_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_write_target_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE twin_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_write_target t SET amount = s.x FROM twin_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_write_target t USING twin_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_write_target WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_write_target_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE twin_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_write_target t SET amount = s.x FROM twin_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_write_target t USING twin_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_write_target WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_write_target_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE twin_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_write_target t SET amount = s.x FROM twin_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_write_target t USING twin_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_write_target WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_write_target (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_write_target (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_write_target_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_write_target_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_write_target_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE fork_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_write_target t SET amount = s.x FROM fork_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_write_target t USING fork_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_write_target WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_write_target_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE fork_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_write_target t SET amount = s.x FROM fork_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_write_target t USING fork_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_write_target WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_write_target_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE fork_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_write_target t SET amount = s.x FROM fork_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_write_target t USING fork_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_write_target WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_write_target (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_write_target (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_write_target_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_write_target_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_write_target_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE shop_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_write_target t SET amount = s.x FROM shop_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_write_target t USING shop_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_write_target WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_write_target_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE shop_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_write_target t SET amount = s.x FROM shop_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_write_target t USING shop_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_write_target WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_write_target_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_write_target record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_write_target.id, rowbranch_write_target.code, rowbranch_write_target.amount, rowbranch_write_target.twice, rowbranch_write_target.rb_branch, rowbranch_write_target.rb_seq, rowbranch_write_target.rb_dead, rowbranch_write_target.layer, rowbranch_write_target.seq, rowbranch_write_target.k, rowbranch_write_target.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_write_target;
  IF op = 1 THEN UPDATE shop_rowbranch_write_target SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_write_target t SET amount = s.x FROM shop_rowbranch_write_target_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_write_target WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_write_target t USING shop_rowbranch_write_target_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_write_target SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_write_target AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_write_target WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_write_target (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_write_target.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_write_target SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_write_target WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_write_target');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_own (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_own (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_own_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_own_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_own_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE twin_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_own t SET amount = s.x FROM twin_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_own t USING twin_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_own WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_own_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE twin_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_own t SET amount = s.x FROM twin_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_own t USING twin_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_own WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_own_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE twin_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_own t SET amount = s.x FROM twin_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_own t USING twin_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_own WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_own (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_own (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_own_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_own_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_own_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE fork_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_own t SET amount = s.x FROM fork_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_own t USING fork_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_own WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_own_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE fork_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_own t SET amount = s.x FROM fork_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_own t USING fork_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_own WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_own_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE fork_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_own t SET amount = s.x FROM fork_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_own t USING fork_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_own WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_own (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_own (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_own_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_own_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_own_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE shop_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_own t SET amount = s.x FROM shop_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_own t USING shop_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_own WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_own_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE shop_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_own t SET amount = s.x FROM shop_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_own t USING shop_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_own WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_own_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_own record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_own.id, rowbranch_own.code, rowbranch_own.amount, rowbranch_own.twice, rowbranch_own.rb_branch, rowbranch_own.rb_seq, rowbranch_own.rb_dead, rowbranch_own.layer, rowbranch_own.seq, rowbranch_own.k, rowbranch_own.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_own;
  IF op = 1 THEN UPDATE shop_rowbranch_own SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_own t SET amount = s.x FROM shop_rowbranch_own_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_own WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_own t USING shop_rowbranch_own_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_own SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_own AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_own WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_own (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_own.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_own SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_own WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_own');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_was (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_was (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_was_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_was_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_was_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE twin_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_was t SET amount = s.x FROM twin_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_was t USING twin_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_was WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_was_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE twin_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_was t SET amount = s.x FROM twin_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_was t USING twin_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_was WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_was_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE twin_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_was t SET amount = s.x FROM twin_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_was t USING twin_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_was WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_was (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_was (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_was_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_was_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_was_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE fork_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_was t SET amount = s.x FROM fork_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_was t USING fork_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_was WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_was_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE fork_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_was t SET amount = s.x FROM fork_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_was t USING fork_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_was WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_was_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE fork_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_was t SET amount = s.x FROM fork_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_was t USING fork_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_was WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_was (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_was (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_was_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_was_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_was_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE shop_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_was t SET amount = s.x FROM shop_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_was t USING shop_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_was WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_was_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE shop_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_was t SET amount = s.x FROM shop_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_was t USING shop_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_was WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_was_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_was record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_was.id, rowbranch_was.code, rowbranch_was.amount, rowbranch_was.twice, rowbranch_was.rb_branch, rowbranch_was.rb_seq, rowbranch_was.rb_dead, rowbranch_was.layer, rowbranch_was.seq, rowbranch_was.k, rowbranch_was.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_was;
  IF op = 1 THEN UPDATE shop_rowbranch_was SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_was t SET amount = s.x FROM shop_rowbranch_was_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_was WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_was t USING shop_rowbranch_was_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_was SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_was AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_was WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_was (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_was.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_was SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_was WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_was');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_given (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_given (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_given_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_given_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_given_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE twin_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_given t SET amount = s.x FROM twin_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_given t USING twin_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_given WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_given_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE twin_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_given t SET amount = s.x FROM twin_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_given t USING twin_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_given WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_given_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE twin_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_given t SET amount = s.x FROM twin_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_given t USING twin_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_given WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_given (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_given (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_given_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_given_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_given_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE fork_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_given t SET amount = s.x FROM fork_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_given t USING fork_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_given WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_given_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE fork_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_given t SET amount = s.x FROM fork_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_given t USING fork_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_given WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_given_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE fork_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_given t SET amount = s.x FROM fork_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_given t USING fork_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_given WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_given (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_given (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_given_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_given_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_given_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE shop_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_given t SET amount = s.x FROM shop_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_given t USING shop_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_given WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_given_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE shop_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_given t SET amount = s.x FROM shop_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_given t USING shop_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_given WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_given_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_given record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_given.id, rowbranch_given.code, rowbranch_given.amount, rowbranch_given.twice, rowbranch_given.rb_branch, rowbranch_given.rb_seq, rowbranch_given.rb_dead, rowbranch_given.layer, rowbranch_given.seq, rowbranch_given.k, rowbranch_given.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_given;
  IF op = 1 THEN UPDATE shop_rowbranch_given SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_given t SET amount = s.x FROM shop_rowbranch_given_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_given WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_given t USING shop_rowbranch_given_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_given SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_given AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_given WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_given (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_given.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_given SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_given WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_given');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_source (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_source (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_source_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_source_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_source_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE twin_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_source t SET amount = s.x FROM twin_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_source t USING twin_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_source WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_source_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE twin_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_source t SET amount = s.x FROM twin_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_source t USING twin_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_source WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_source_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE twin_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_source t SET amount = s.x FROM twin_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_source t USING twin_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_source WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_source (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_source (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_source_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_source_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_source_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE fork_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_source t SET amount = s.x FROM fork_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_source t USING fork_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_source WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_source_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE fork_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_source t SET amount = s.x FROM fork_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_source t USING fork_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_source WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_source_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE fork_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_source t SET amount = s.x FROM fork_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_source t USING fork_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_source WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_source (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_source (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_source_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_source_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_source_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE shop_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_source t SET amount = s.x FROM shop_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_source t USING shop_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_source WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_source_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE shop_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_source t SET amount = s.x FROM shop_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_source t USING shop_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_source WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_source_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_source record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_source.id, rowbranch_source.code, rowbranch_source.amount, rowbranch_source.twice, rowbranch_source.rb_branch, rowbranch_source.rb_seq, rowbranch_source.rb_dead, rowbranch_source.layer, rowbranch_source.seq, rowbranch_source.k, rowbranch_source.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_source;
  IF op = 1 THEN UPDATE shop_rowbranch_source SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_source t SET amount = s.x FROM shop_rowbranch_source_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_source WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_source t USING shop_rowbranch_source_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_source SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_source AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_source WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_source (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_source.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_source SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_source WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_source');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_before (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_before (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_before_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_before_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_before_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE twin_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_before t SET amount = s.x FROM twin_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_before t USING twin_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_before WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_before_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE twin_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_before t SET amount = s.x FROM twin_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_before t USING twin_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_before WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_before_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE twin_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_before t SET amount = s.x FROM twin_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_before t USING twin_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_before WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_before (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_before (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_before_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_before_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_before_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE fork_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_before t SET amount = s.x FROM fork_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_before t USING fork_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_before WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_before_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE fork_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_before t SET amount = s.x FROM fork_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_before t USING fork_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_before WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_before_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE fork_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_before t SET amount = s.x FROM fork_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_before t USING fork_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_before WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_before (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_before (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_before_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_before_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_before_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE shop_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_before t SET amount = s.x FROM shop_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_before t USING shop_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_before WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_before_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE shop_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_before t SET amount = s.x FROM shop_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_before t USING shop_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_before WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_before_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_before record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_before.id, rowbranch_before.code, rowbranch_before.amount, rowbranch_before.twice, rowbranch_before.rb_branch, rowbranch_before.rb_seq, rowbranch_before.rb_dead, rowbranch_before.layer, rowbranch_before.seq, rowbranch_before.k, rowbranch_before.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_before;
  IF op = 1 THEN UPDATE shop_rowbranch_before SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_before t SET amount = s.x FROM shop_rowbranch_before_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_before WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_before t USING shop_rowbranch_before_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_before SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_before AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_before WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_before (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_before.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_before SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_before WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_before');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_inherited (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_inherited (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_inherited_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_inherited_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_inherited_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE twin_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_inherited t SET amount = s.x FROM twin_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_inherited t USING twin_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_inherited WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_inherited_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE twin_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_inherited t SET amount = s.x FROM twin_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_inherited t USING twin_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_inherited WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_inherited_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE twin_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_inherited t SET amount = s.x FROM twin_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_inherited t USING twin_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_inherited WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_inherited (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_inherited (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_inherited_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_inherited_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_inherited_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE fork_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_inherited t SET amount = s.x FROM fork_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_inherited t USING fork_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_inherited WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_inherited_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE fork_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_inherited t SET amount = s.x FROM fork_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_inherited t USING fork_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_inherited WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_inherited_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE fork_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_inherited t SET amount = s.x FROM fork_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_inherited t USING fork_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_inherited WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_inherited (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_inherited (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_inherited_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_inherited_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_inherited_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE shop_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_inherited t SET amount = s.x FROM shop_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_inherited t USING shop_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_inherited WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_inherited_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE shop_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_inherited t SET amount = s.x FROM shop_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_inherited t USING shop_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_inherited WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_inherited_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_inherited record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_inherited.id, rowbranch_inherited.code, rowbranch_inherited.amount, rowbranch_inherited.twice, rowbranch_inherited.rb_branch, rowbranch_inherited.rb_seq, rowbranch_inherited.rb_dead, rowbranch_inherited.layer, rowbranch_inherited.seq, rowbranch_inherited.k, rowbranch_inherited.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_inherited;
  IF op = 1 THEN UPDATE shop_rowbranch_inherited SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_inherited t SET amount = s.x FROM shop_rowbranch_inherited_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_inherited WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_inherited t USING shop_rowbranch_inherited_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_inherited SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_inherited AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_inherited WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_inherited (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_inherited.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_inherited SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_inherited WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_inherited');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_moved (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_moved (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_moved_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_moved_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_moved_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE twin_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_moved t SET amount = s.x FROM twin_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_moved t USING twin_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_moved WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_moved_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE twin_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_moved t SET amount = s.x FROM twin_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_moved t USING twin_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_moved WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_moved_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE twin_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_moved t SET amount = s.x FROM twin_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_moved t USING twin_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_moved WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_moved (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_moved (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_moved_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_moved_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_moved_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE fork_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_moved t SET amount = s.x FROM fork_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_moved t USING fork_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_moved WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_moved_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE fork_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_moved t SET amount = s.x FROM fork_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_moved t USING fork_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_moved WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_moved_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE fork_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_moved t SET amount = s.x FROM fork_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_moved t USING fork_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_moved WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_moved (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_moved (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_moved_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_moved_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_moved_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE shop_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_moved t SET amount = s.x FROM shop_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_moved t USING shop_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_moved WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_moved_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE shop_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_moved t SET amount = s.x FROM shop_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_moved t USING shop_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_moved WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_moved_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_moved record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_moved.id, rowbranch_moved.code, rowbranch_moved.amount, rowbranch_moved.twice, rowbranch_moved.rb_branch, rowbranch_moved.rb_seq, rowbranch_moved.rb_dead, rowbranch_moved.layer, rowbranch_moved.seq, rowbranch_moved.k, rowbranch_moved.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_moved;
  IF op = 1 THEN UPDATE shop_rowbranch_moved SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_moved t SET amount = s.x FROM shop_rowbranch_moved_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_moved WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_moved t USING shop_rowbranch_moved_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_moved SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_moved AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_moved WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_moved (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_moved.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_moved SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_moved WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_moved');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_rowbranch_checked (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_rowbranch_checked (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_rowbranch_checked_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_rowbranch_checked_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_rowbranch_checked_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE twin_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_checked t SET amount = s.x FROM twin_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_checked t USING twin_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_checked WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_checked_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE twin_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_checked t SET amount = s.x FROM twin_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_checked t USING twin_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_checked WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_rowbranch_checked_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE twin_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_rowbranch_checked t SET amount = s.x FROM twin_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_rowbranch_checked t USING twin_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_rowbranch_checked WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_rowbranch_checked (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_rowbranch_checked (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_rowbranch_checked_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_rowbranch_checked_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_rowbranch_checked_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE fork_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_checked t SET amount = s.x FROM fork_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_checked t USING fork_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_checked WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_checked_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE fork_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_checked t SET amount = s.x FROM fork_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_checked t USING fork_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_checked WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_rowbranch_checked_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE fork_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_rowbranch_checked t SET amount = s.x FROM fork_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_rowbranch_checked t USING fork_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_rowbranch_checked WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_rowbranch_checked (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_rowbranch_checked (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_rowbranch_checked_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_rowbranch_checked_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_rowbranch_checked_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE shop_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_checked t SET amount = s.x FROM shop_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_checked t USING shop_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_checked WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_checked_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE shop_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_checked t SET amount = s.x FROM shop_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_checked t USING shop_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_checked WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_rowbranch_checked_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE rowbranch_checked record; v int;
BEGIN
  IF false THEN PERFORM rowbranch_checked.id, rowbranch_checked.code, rowbranch_checked.amount, rowbranch_checked.twice, rowbranch_checked.rb_branch, rowbranch_checked.rb_seq, rowbranch_checked.rb_dead, rowbranch_checked.layer, rowbranch_checked.seq, rowbranch_checked.k, rowbranch_checked.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO rowbranch_checked;
  IF op = 1 THEN UPDATE shop_rowbranch_checked SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_rowbranch_checked t SET amount = s.x FROM shop_rowbranch_checked_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_rowbranch_checked WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_rowbranch_checked t USING shop_rowbranch_checked_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_rowbranch_checked SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_rowbranch_checked AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_rowbranch_checked WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_rowbranch_checked (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_rowbranch_checked.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_rowbranch_checked SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_rowbranch_checked WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_rowbranch_checked');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_t (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_t (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_t_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_t_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_t_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE twin_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_t t SET amount = s.x FROM twin_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_t t USING twin_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_t WHERE id = (SELECT min(id) FROM twin_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_t SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_t_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE twin_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_t t SET amount = s.x FROM twin_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_t t USING twin_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_t WHERE id = (SELECT min(id) FROM twin_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_t SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_t_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE twin_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_t t SET amount = s.x FROM twin_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_t t USING twin_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_t WHERE id = (SELECT min(id) FROM twin_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_t SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_t (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_t (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_t_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_t_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_t_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE fork_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_t t SET amount = s.x FROM fork_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_t t USING fork_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_t WHERE id = (SELECT min(id) FROM fork_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_t SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_t_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE fork_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_t t SET amount = s.x FROM fork_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_t t USING fork_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_t WHERE id = (SELECT min(id) FROM fork_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_t SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_t_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE fork_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_t t SET amount = s.x FROM fork_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_t t USING fork_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_t WHERE id = (SELECT min(id) FROM fork_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_t SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_t (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_t (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_t_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_t_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_t_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE shop_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_t t SET amount = s.x FROM shop_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_t t USING shop_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_t WHERE id = (SELECT min(id) FROM shop_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_t SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_t_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE shop_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_t t SET amount = s.x FROM shop_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_t t USING shop_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_t WHERE id = (SELECT min(id) FROM shop_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_t SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_t_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE t record; v int;
BEGIN
  IF false THEN PERFORM t.id, t.code, t.amount, t.twice, t.rb_branch, t.rb_seq, t.rb_dead, t.layer, t.seq, t.k, t.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO t;
  IF op = 1 THEN UPDATE shop_t SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_t t SET amount = s.x FROM shop_t_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_t (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_t (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_t (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_t (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_t WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_t t USING shop_t_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_t SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_t AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_t WHERE id = (SELECT min(id) FROM shop_t WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_t (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_t.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_t SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_t WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_t');
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE twin_s (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO twin_s (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE twin_s_source (k int PRIMARY KEY, x int) \;
INSERT INTO twin_s_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION twin_s_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE twin_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_s t SET amount = s.x FROM twin_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_s t USING twin_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_s WHERE id = (SELECT min(id) FROM twin_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_s SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_s_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE twin_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_s t SET amount = s.x FROM twin_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_s t USING twin_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_s WHERE id = (SELECT min(id) FROM twin_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_s SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION twin_s_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE twin_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE twin_s t SET amount = s.x FROM twin_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO twin_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO twin_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO twin_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO twin_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM twin_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO twin_s t USING twin_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE twin_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO twin_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM twin_s WHERE id = (SELECT min(id) FROM twin_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO twin_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = twin_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE twin_s SET id = id + 100 WHERE id = (SELECT min(id) FROM twin_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE fork_s (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO fork_s (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE fork_s_source (k int PRIMARY KEY, x int) \;
INSERT INTO fork_s_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION fork_s_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE fork_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_s t SET amount = s.x FROM fork_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_s t USING fork_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_s WHERE id = (SELECT min(id) FROM fork_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_s SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_s_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE fork_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_s t SET amount = s.x FROM fork_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_s t USING fork_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_s WHERE id = (SELECT min(id) FROM fork_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_s SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION fork_s_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE fork_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE fork_s t SET amount = s.x FROM fork_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO fork_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO fork_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO fork_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO fork_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM fork_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO fork_s t USING fork_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE fork_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO fork_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM fork_s WHERE id = (SELECT min(id) FROM fork_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO fork_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = fork_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE fork_s SET id = id + 100 WHERE id = (SELECT min(id) FROM fork_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
CREATE TABLE shop_s (id int PRIMARY KEY, code text UNIQUE, amount int, twice int GENERATED ALWAYS AS (amount * 2) STORED) \;
INSERT INTO shop_s (id, code, amount) SELECT k, $q$c$q$ || k, k * 10 FROM generate_series(1, 9) k \;
CREATE TABLE shop_s_source (k int PRIMARY KEY, x int) \;
INSERT INTO shop_s_source VALUES (4, 400), (5, 500), (6, 600) \;
CREATE FUNCTION shop_s_e(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict error
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE shop_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_s t SET amount = s.x FROM shop_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_s t USING shop_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_s WHERE id = (SELECT min(id) FROM shop_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_s SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_s_v(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_variable
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE shop_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_s t SET amount = s.x FROM shop_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_s t USING shop_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_s WHERE id = (SELECT min(id) FROM shop_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_s SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$ \;
CREATE FUNCTION shop_s_c(op int) RETURNS int LANGUAGE plpgsql AS $f$
#variable_conflict use_column
DECLARE s record; v int;
BEGIN
  IF false THEN PERFORM s.id, s.code, s.amount, s.twice, s.rb_branch, s.rb_seq, s.rb_dead, s.layer, s.seq, s.k, s.x; END IF;
  SELECT 1 AS id, 'r' AS code, 2 AS amount, 3 AS twice, 4 AS rb_branch, 5 AS rb_seq, false AS rb_dead, 6 AS layer, 7 AS seq, 8 AS k, 9 AS x INTO s;
  IF op = 1 THEN UPDATE shop_s SET amount = amount + 1 WHERE id = 2 RETURNING amount INTO v;
  ELSIF op = 2 THEN UPDATE shop_s t SET amount = s.x FROM shop_s_source s WHERE s.k = t.id AND s.k = 4 RETURNING s.x INTO v;
  ELSIF op = 3 THEN INSERT INTO shop_s (id, code, amount) VALUES (3, $q$n3$q$, 8) ON CONFLICT (id) DO UPDATE SET amount = 8 RETURNING amount INTO v;
  ELSIF op = 4 THEN INSERT INTO shop_s (id, code, amount) VALUES (30, $q$c5$q$, 9) ON CONFLICT (code) DO UPDATE SET amount = 9 RETURNING id INTO v;
  ELSIF op = 5 THEN INSERT INTO shop_s (id, code, amount) VALUES (31, $q$c6$q$, 9) ON CONFLICT DO NOTHING RETURNING id INTO v;
  ELSIF op = 6 THEN INSERT INTO shop_s (id, code, amount) VALUES (32, $q$n32$q$, 1) RETURNING twice INTO v;
  ELSIF op = 7 THEN DELETE FROM shop_s WHERE id = 8 RETURNING amount INTO v;
  ELSIF op = 8 THEN MERGE INTO shop_s t USING shop_s_source s ON t.id = s.k WHEN MATCHED THEN UPDATE SET amount = t.amount + 1;
    GET DIAGNOSTICS v = ROW_COUNT;
  ELSIF op = 9 THEN UPDATE shop_s SET code = code || $q$u$q$ WHERE id = 7 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 10 THEN INSERT INTO shop_s AS t (id, code, amount) VALUES (9, $q$c9$q$, 5) ON CONFLICT (id) DO UPDATE SET amount = t.amount + excluded.amount RETURNING twice INTO v;
  ELSIF op = 11 THEN DELETE FROM shop_s WHERE id = (SELECT min(id) FROM shop_s WHERE id > 2 AND id < 100) RETURNING old.amount + coalesce(new.amount, 0) INTO v;
  ELSIF op = 12 THEN INSERT INTO shop_s (id, code, amount) VALUES (1, $q$c1$q$, 3) ON CONFLICT (id) DO UPDATE SET amount = shop_s.amount + 1 RETURNING old.amount + new.amount INTO v;
  ELSIF op = 13 THEN UPDATE shop_s SET id = id + 100 WHERE id = (SELECT min(id) FROM shop_s WHERE id < 100) RETURNING old.id + new.id INTO v;
  END IF;
  RETURN coalesce(v, -1);
END $f$;
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.enable('shop_s');
\o
\c
SET client_min_messages = warning;
\o /dev/null
SELECT rowbranch.create_branch('f');
\o
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE twin_terror SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE shop_terror SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_terror r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_terror r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE twin_tuse_variable SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE shop_tuse_variable SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_tuse_variable r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_tuse_variable r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE twin_tuse_column SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE shop_tuse_column SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_tuse_column r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_tuse_column r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_old_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_old_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_old r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_old r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_new_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_new_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_new r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_new r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_excluded_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_excluded_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_excluded r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_excluded r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_seen_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_seen_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_seen r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_seen r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_write_target_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_write_target_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_write_target r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_write_target r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_own_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_own_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_own r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_own r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_was_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_was_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_was r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_was r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_given_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_given_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_given r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_given r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_source_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_source_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_source r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_source r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_before_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_before_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_before r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_before r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_inherited_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_inherited_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_inherited r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_inherited r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_moved_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_moved_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_moved r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_moved r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_rowbranch_checked_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_rowbranch_checked_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_checked r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_rowbranch_checked r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_t_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_t_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_t r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_t r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT twin_s_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT shop_s_c(13);
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_s r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM twin_s r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE fork_terror SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_terror SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_terror r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_terror r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE fork_tuse_variable SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_tuse_variable SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_tuse_variable r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_tuse_variable r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
UPDATE fork_tuse_column SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
UPDATE shop_tuse_column SET amount = amount + 1 WHERE id = 1 RETURNING id, amount, twice;
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_tuse_column r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_tuse_column r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_old_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_old_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_old r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_old r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_new_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_new_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_new r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_new r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_excluded_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_excluded_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_excluded r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_excluded r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_seen_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_seen_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_seen r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_seen r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_write_target_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_write_target_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_write_target r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_write_target r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_own_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_own_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_own r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_own r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_was_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_was_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_was r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_was r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_given_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_given_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_given r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_given r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_source_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_source_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_source r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_source r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_before_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_before_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_before r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_before r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_inherited_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_inherited_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_inherited r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_inherited r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_moved_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_moved_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_moved r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_moved r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_rowbranch_checked_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_rowbranch_checked_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_rowbranch_checked r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_rowbranch_checked r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_t_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_t_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_t r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_t r;
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_e(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_v(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(1);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(2);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(3);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(4);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(5);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(6);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(7);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(8);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(9);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(10);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(11);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(12);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'main';
SELECT fork_s_c(13);
\c
SET client_min_messages = warning;
SET rowbranch.branch = 'f';
SELECT shop_s_c(13);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM shop_s r;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(row_to_json(r)::text, ' ' ORDER BY r.id) FROM fork_s r;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_fv;
