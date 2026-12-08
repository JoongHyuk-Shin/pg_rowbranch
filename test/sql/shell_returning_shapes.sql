\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE SEQUENCE items_s \;
CREATE TABLE items (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, note text, s bigint DEFAULT nextval('items_s')) \;
INSERT INTO items SELECT k, 'v' || k, k, NULL FROM generate_series(1, 22) k;
CREATE SEQUENCE items_f_s \;
CREATE TABLE items_f (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, note text, s bigint DEFAULT nextval('items_f_s')) \;
INSERT INTO items_f SELECT k, 'v' || k, k, NULL FROM generate_series(1, 22) k;
CREATE SEQUENCE items_m_s \;
CREATE TABLE items_m (id int PRIMARY KEY, val text NOT NULL, n int DEFAULT 7, note text, s bigint DEFAULT nextval('items_m_s')) \;
INSERT INTO items_m SELECT k, 'v' || k, k, NULL FROM generate_series(1, 22) k;
SELECT rowbranch.enable('items');
SELECT rowbranch.create_branch('f');
CREATE ROLE rb_cols;
GRANT SELECT (id, val), UPDATE (val) ON items, items_f, items_m TO rb_cols;
\o
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = 'own' || id WHERE id BETWEEN 11 AND 20 \; DELETE FROM items WHERE id = 19;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = 'own' || id WHERE id BETWEEN 11 AND 20 \; DELETE FROM items_f WHERE id = 19;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (val, n) = (val || '!', n * 2) WHERE id IN (1, 11) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (val || '!', n * 2) WHERE id IN (1, 11) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (val, n) = (val || '!', n * 2) WHERE id IN (1, 11) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (val || '!', n * 2) WHERE id IN (1, 11) RETURNING * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
ALTER TABLE items ALTER COLUMN n SET DEFAULT 42;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
ALTER TABLE items_f ALTER COLUMN n SET DEFAULT 42;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
ALTER TABLE items_m ALTER COLUMN n SET DEFAULT 42;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET n = DEFAULT, note = DEFAULT WHERE id IN (2, 12) RETURNING id, n, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET n = DEFAULT, note = DEFAULT WHERE id IN (2, 12) RETURNING id, n, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET n = DEFAULT, note = DEFAULT WHERE id IN (2, 12) RETURNING id, n, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET n = DEFAULT, note = DEFAULT WHERE id IN (2, 12) RETURNING id, n, note \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = val || '?' WHERE id IN (3, 13) RETURNING id, old.val, new.val, old.n, old.val || '>' || new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = val || '?' WHERE id IN (3, 13) RETURNING id, old.val, new.val, old.n, old.val || '>' || new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET val = val || '?' WHERE id IN (3, 13) RETURNING id, old.val, new.val, old.n, old.val || '>' || new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET val = val || '?' WHERE id IN (3, 13) RETURNING id, old.val, new.val, old.n, old.val || '>' || new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f AS x SET val = 'q' WHERE x.id IN (4, 14) RETURNING x.*, old.*, new.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items AS x SET val = 'q' WHERE x.id IN (4, 14) RETURNING x.*, old.*, new.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m AS x SET val = 'q' WHERE x.id IN (4, 14) RETURNING x.*, old.*, new.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items AS x SET val = 'q' WHERE x.id IN (4, 14) RETURNING x.*, old.*, new.* \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_f WHERE id IN (5, 15) RETURNING old.*, new.val, * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM items WHERE id IN (5, 15) RETURNING old.*, new.val, * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_m WHERE id IN (5, 15) RETURNING old.*, new.val, * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items WHERE id IN (5, 15) RETURNING old.*, new.val, * \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_f AS d WHERE d.id IN (6, 16) RETURNING d.*, old.val, new.id IS NULL \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
DELETE FROM items AS d WHERE d.id IN (6, 16) RETURNING d.*, old.val, new.id IS NULL \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items_m AS d WHERE d.id IN (6, 16) RETURNING d.*, old.val, new.id IS NULL \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
DELETE FROM items AS d WHERE d.id IN (6, 16) RETURNING d.*, old.val, new.id IS NULL \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = val || '#' WHERE id BETWEEN 7 AND 10 OR id BETWEEN 17 AND 20 RETURNING id, old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = val || '#' WHERE id BETWEEN 7 AND 10 OR id BETWEEN 17 AND 20 RETURNING id, old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET val = val || '#' WHERE id BETWEEN 7 AND 10 OR id BETWEEN 17 AND 20 RETURNING id, old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET val = val || '#' WHERE id BETWEEN 7 AND 10 OR id BETWEEN 17 AND 20 RETURNING id, old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (val) = ROW('r' || id) WHERE id IN (1, 11) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (val) = ROW('r' || id) WHERE id IN (1, 11) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (val) = ROW('r' || id) WHERE id IN (1, 11) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (val) = ROW('r' || id) WHERE id IN (1, 11) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE p AS UPDATE items_f SET (val, n) = ($1, DEFAULT) WHERE id = $2 RETURNING old.val, new.val, n \; EXECUTE p('pp', 2) \; EXECUTE p('pq', 12) \; DEALLOCATE p;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
PREPARE p AS UPDATE items SET (val, n) = ($1, DEFAULT) WHERE id = $2 RETURNING old.val, new.val, n \; EXECUTE p('pp', 2) \; EXECUTE p('pq', 12) \; DEALLOCATE p;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE p AS UPDATE items_m SET (val, n) = ($1, DEFAULT) WHERE id = $2 RETURNING old.val, new.val, n \; EXECUTE p('pp', 2) \; EXECUTE p('pq', 12) \; DEALLOCATE p;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
PREPARE p AS UPDATE items SET (val, n) = ($1, DEFAULT) WHERE id = $2 RETURNING old.val, new.val, n \; EXECUTE p('pp', 2) \; EXECUTE p('pq', 12) \; DEALLOCATE p;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET (val, n) = (DEFAULT, 1) WHERE id = 3;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (DEFAULT, 1) WHERE id = 3;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET (val, n) = (DEFAULT, 1) WHERE id = 3;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET (val, n) = (DEFAULT, 1) WHERE id = 3;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = 'w' WHERE id = 99 RETURNING old.val;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = 'w' WHERE id = 99 RETURNING old.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET val = 'w' WHERE id = 99 RETURNING old.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET val = 'w' WHERE id = 99 RETURNING old.val;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_f SET val = val || 'W' WHERE id IN (4, 14) RETURNING items_f, old, new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
UPDATE items SET val = val || 'W' WHERE id IN (4, 14) RETURNING items, old, new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items_m SET val = val || 'W' WHERE id IN (4, 14) RETURNING items_m, old, new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
UPDATE items SET val = val || 'W' WHERE id IN (4, 14) RETURNING items, old, new \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_f SET val = 'p' WHERE id IN (8, 18) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p' WHERE id IN (8, 18) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_m SET val = 'p' WHERE id IN (8, 18) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p' WHERE id IN (8, 18) RETURNING old.val, new.val \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_f SET val = 'p2' WHERE id = 8 RETURNING *;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p2' WHERE id = 8 RETURNING *;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_m SET val = 'p2' WHERE id = 8 RETURNING *;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p2' WHERE id = 8 RETURNING *;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_f SET val = 'p3' WHERE id = 8 RETURNING old.n;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p3' WHERE id = 8 RETURNING old.n;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items_m SET val = 'p3' WHERE id = 8 RETURNING old.n;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SET SESSION AUTHORIZATION rb_cols \; UPDATE items SET val = 'p3' WHERE id = 8 RETURNING old.n;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_f ORDER BY id;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
SELECT * FROM items ORDER BY id;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items_m ORDER BY id;
\c
SET rowbranch.branch = 'main';
\set VERBOSITY sqlstate
SELECT * FROM items ORDER BY id;
\c
SET rowbranch.branch = 'f';
SELECT nextval('items_s');
UPDATE items SET s = DEFAULT WHERE id = 21 RETURNING s;
SELECT nextval('items_s');
\c
SET rowbranch.branch = 'f';
SELECT nextval('items_s');
UPDATE items SET s = DEFAULT WHERE id = 11 RETURNING s;
SELECT nextval('items_s');
\c
SET rowbranch.branch = 'main';
SELECT nextval('items_s');
UPDATE items SET s = DEFAULT WHERE id = 21 RETURNING s;
SELECT nextval('items_s');
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET (val, n) = (val, n) WHERE id = 1 RETURNING *$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET n = DEFAULT WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items x SET val = 'a' WHERE id = 1 RETURNING x.*, old.*, new.*, old.val || new.val$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$DELETE FROM items d WHERE id = 1 RETURNING d.*, old.*, new.val$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET (val, n) = (SELECT 'a', 1) WHERE id = 1$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET val = 'a' WHERE id = 1 RETURNING old$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items SET val = 'a' WHERE id = 1 RETURNING WITH (OLD AS o) o.val$rb$) AS shape;
\c
SET rowbranch.branch = 'f';
\set VERBOSITY sqlstate
CREATE FUNCTION pg_temp.plan_shape(statement text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  line text;
BEGIN
  FOR line IN EXECUTE 'EXPLAIN (COSTS OFF) ' || statement LOOP
    IF line ~ '^(Insert on|Update on|Delete on) [a-z_]+' THEN
      RETURN regexp_replace(substring(line FROM '^(?:Insert on|Update on|Delete on) [a-z_]+'), '_[0-9]*$', '');
    END IF;
  END LOOP;
  RETURN '';
END
$f$;
SELECT pg_temp.plan_shape($rb$UPDATE items AS old SET val = 'a' WHERE id = 1 RETURNING old.val$rb$) AS shape;
\c
SET client_min_messages = warning;
DROP TABLE items_f, items_m, items;
DROP SEQUENCE IF EXISTS items_s, items_f_s, items_m_s;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP OWNED BY rb_cols;
DROP ROLE rb_cols;
