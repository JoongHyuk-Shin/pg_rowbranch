\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch \; CREATE TABLE shop (id int PRIMARY KEY, qty int, note text,
  twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL, thrice int GENERATED ALWAYS AS (qty * 3) STORED) \;
INSERT INTO shop SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \;
CREATE TABLE shop_log (n serial, ev text, old_qty int, new_qty int, old_twice int, new_twice int, old_thrice int, new_thrice int) \;
CREATE FUNCTION shop_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO shop_log (ev, new_qty, new_twice, new_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, NEW.qty, NEW.twice, NEW.thrice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO shop_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
      VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, NEW.qty, OLD.twice, NEW.twice, OLD.thrice, NEW.thrice);
  ELSE
    INSERT INTO shop_log (ev, old_qty, old_twice, old_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, OLD.twice, OLD.thrice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER shop_a AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_seen('after') \;
CREATE TRIGGER shop_b BEFORE INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION shop_seen('before') \; CREATE FUNCTION shop_assign() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  NEW.twice := 99;
  NEW.thrice := 99;
  IF NEW.note = 'bump' THEN NEW.qty := NEW.qty + 100; END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER shop_0 BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION shop_assign() \;
CREATE FUNCTION shop_updated() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
    SELECT 'updated rows', (SELECT count(*) FROM o), (SELECT count(*) FROM n), (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n),
           (SELECT sum(thrice) FROM o), (SELECT sum(thrice) FROM n);
  RETURN NULL;
END $$ \;
CREATE FUNCTION shop_inserted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_log (ev, new_qty, new_twice, new_thrice) SELECT 'inserted rows', count(*), sum(twice), sum(thrice) FROM n;
  RETURN NULL;
END $$ \;
CREATE FUNCTION shop_deleted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_log (ev, old_qty, old_twice, old_thrice) SELECT 'deleted rows', count(*), sum(twice), sum(thrice) FROM o;
  RETURN NULL;
END $$ \;
CREATE FUNCTION shop_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_log (ev) VALUES (TG_WHEN || ' ' || TG_OP);
  RETURN NULL;
END $$ \;
CREATE TRIGGER shop_su AFTER UPDATE ON shop REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION shop_updated() \;
CREATE TRIGGER shop_si AFTER INSERT ON shop REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION shop_inserted() \;
CREATE TRIGGER shop_sd AFTER DELETE ON shop REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION shop_deleted() \;
CREATE TRIGGER shop_tb BEFORE TRUNCATE ON shop FOR EACH STATEMENT EXECUTE FUNCTION shop_statement() \;
CREATE TRIGGER shop_ta AFTER TRUNCATE ON shop FOR EACH STATEMENT EXECUTE FUNCTION shop_statement() \;
CREATE TRIGGER shop_w AFTER UPDATE ON shop FOR EACH ROW WHEN (NEW.twice > OLD.twice AND NEW.thrice > OLD.thrice)
  EXECUTE FUNCTION shop_seen('when twice grew') \;
CREATE CONSTRAINT TRIGGER shop_d AFTER INSERT OR UPDATE ON shop DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  EXECUTE FUNCTION shop_seen('deferred') \;
    CREATE TABLE shop_par (id int PRIMARY KEY, v int) \; INSERT INTO shop_par SELECT k, k FROM generate_series(1, 60) k \;
    CREATE TABLE shop_kid (id int PRIMARY KEY, qty int REFERENCES shop_par ON DELETE CASCADE ON UPDATE CASCADE, note text,
  twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL, thrice int GENERATED ALWAYS AS (qty * 3) STORED) \;
INSERT INTO shop_kid SELECT k, k + 2 - 2, 'n' FROM generate_series(1, 60) k \;
CREATE TABLE shop_kid_log (n serial, ev text, old_qty int, new_qty int, old_twice int, new_twice int, old_thrice int, new_thrice int) \;
CREATE FUNCTION shop_kid_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO shop_kid_log (ev, new_qty, new_twice, new_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, NEW.qty, NEW.twice, NEW.thrice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO shop_kid_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
      VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, NEW.qty, OLD.twice, NEW.twice, OLD.thrice, NEW.thrice);
  ELSE
    INSERT INTO shop_kid_log (ev, old_qty, old_twice, old_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, OLD.twice, OLD.thrice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER shop_kid_a AFTER INSERT OR UPDATE OR DELETE ON shop_kid FOR EACH ROW EXECUTE FUNCTION shop_kid_seen('after') \;
CREATE TRIGGER shop_kid_b BEFORE INSERT OR UPDATE OR DELETE ON shop_kid FOR EACH ROW EXECUTE FUNCTION shop_kid_seen('before') \; CREATE TABLE twin (id int PRIMARY KEY, qty int, note text,
  twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL, thrice int GENERATED ALWAYS AS (qty * 3) STORED) \;
INSERT INTO twin SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \;
CREATE TABLE twin_log (n serial, ev text, old_qty int, new_qty int, old_twice int, new_twice int, old_thrice int, new_thrice int) \;
CREATE FUNCTION twin_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO twin_log (ev, new_qty, new_twice, new_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, NEW.qty, NEW.twice, NEW.thrice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO twin_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
      VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, NEW.qty, OLD.twice, NEW.twice, OLD.thrice, NEW.thrice);
  ELSE
    INSERT INTO twin_log (ev, old_qty, old_twice, old_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, OLD.twice, OLD.thrice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER twin_a AFTER INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_seen('after') \;
CREATE TRIGGER twin_b BEFORE INSERT OR UPDATE OR DELETE ON twin FOR EACH ROW EXECUTE FUNCTION twin_seen('before') \; CREATE FUNCTION twin_assign() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  NEW.twice := 99;
  NEW.thrice := 99;
  IF NEW.note = 'bump' THEN NEW.qty := NEW.qty + 100; END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER twin_0 BEFORE INSERT OR UPDATE ON twin FOR EACH ROW EXECUTE FUNCTION twin_assign() \;
CREATE FUNCTION twin_updated() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
    SELECT 'updated rows', (SELECT count(*) FROM o), (SELECT count(*) FROM n), (SELECT sum(twice) FROM o), (SELECT sum(twice) FROM n),
           (SELECT sum(thrice) FROM o), (SELECT sum(thrice) FROM n);
  RETURN NULL;
END $$ \;
CREATE FUNCTION twin_inserted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_log (ev, new_qty, new_twice, new_thrice) SELECT 'inserted rows', count(*), sum(twice), sum(thrice) FROM n;
  RETURN NULL;
END $$ \;
CREATE FUNCTION twin_deleted() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_log (ev, old_qty, old_twice, old_thrice) SELECT 'deleted rows', count(*), sum(twice), sum(thrice) FROM o;
  RETURN NULL;
END $$ \;
CREATE FUNCTION twin_statement() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_log (ev) VALUES (TG_WHEN || ' ' || TG_OP);
  RETURN NULL;
END $$ \;
CREATE TRIGGER twin_su AFTER UPDATE ON twin REFERENCING OLD TABLE AS o NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION twin_updated() \;
CREATE TRIGGER twin_si AFTER INSERT ON twin REFERENCING NEW TABLE AS n FOR EACH STATEMENT EXECUTE FUNCTION twin_inserted() \;
CREATE TRIGGER twin_sd AFTER DELETE ON twin REFERENCING OLD TABLE AS o FOR EACH STATEMENT EXECUTE FUNCTION twin_deleted() \;
CREATE TRIGGER twin_tb BEFORE TRUNCATE ON twin FOR EACH STATEMENT EXECUTE FUNCTION twin_statement() \;
CREATE TRIGGER twin_ta AFTER TRUNCATE ON twin FOR EACH STATEMENT EXECUTE FUNCTION twin_statement() \;
CREATE TRIGGER twin_w AFTER UPDATE ON twin FOR EACH ROW WHEN (NEW.twice > OLD.twice AND NEW.thrice > OLD.thrice)
  EXECUTE FUNCTION twin_seen('when twice grew') \;
CREATE CONSTRAINT TRIGGER twin_d AFTER INSERT OR UPDATE ON twin DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
  EXECUTE FUNCTION twin_seen('deferred') \;
    CREATE TABLE twin_par (id int PRIMARY KEY, v int) \; INSERT INTO twin_par SELECT k, k FROM generate_series(1, 60) k \;
    CREATE TABLE twin_kid (id int PRIMARY KEY, qty int REFERENCES twin_par ON DELETE CASCADE ON UPDATE CASCADE, note text,
  twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL, thrice int GENERATED ALWAYS AS (qty * 3) STORED) \;
INSERT INTO twin_kid SELECT k, k + 2 - 2, 'n' FROM generate_series(1, 60) k \;
CREATE TABLE twin_kid_log (n serial, ev text, old_qty int, new_qty int, old_twice int, new_twice int, old_thrice int, new_thrice int) \;
CREATE FUNCTION twin_kid_seen() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO twin_kid_log (ev, new_qty, new_twice, new_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, NEW.qty, NEW.twice, NEW.thrice);
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO twin_kid_log (ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice)
      VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, NEW.qty, OLD.twice, NEW.twice, OLD.thrice, NEW.thrice);
  ELSE
    INSERT INTO twin_kid_log (ev, old_qty, old_twice, old_thrice) VALUES (TG_ARGV[0] || ' ' || TG_OP, OLD.qty, OLD.twice, OLD.thrice);
    RETURN OLD;
  END IF;
  RETURN NEW;
END $$ \;
CREATE TRIGGER twin_kid_a AFTER INSERT OR UPDATE OR DELETE ON twin_kid FOR EACH ROW EXECUTE FUNCTION twin_kid_seen('after') \;
CREATE TRIGGER twin_kid_b BEFORE INSERT OR UPDATE OR DELETE ON twin_kid FOR EACH ROW EXECUTE FUNCTION twin_kid_seen('before') \; SELECT rowbranch.enable('shop') \; SELECT rowbranch.enable('shop_par') \; SELECT rowbranch.enable('shop_kid') \;
  SELECT rowbranch.create_branch('f') \; CREATE VIEW shop_v AS SELECT * FROM shop \; CREATE VIEW twin_v AS SELECT * FROM twin;
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
\o /dev/null
SET rowbranch.branch = 'f' \; UPDATE shop SET note = note WHERE id > 40 \; UPDATE shop_par SET v = v WHERE id > 40 \;
         UPDATE shop_kid SET note = note WHERE id > 40 \; SET CONSTRAINTS ALL IMMEDIATE \;
         TRUNCATE shop_log, shop_kid_log;
\o
\c
\o /dev/null
SET rowbranch.branch = 'main' \; UPDATE twin SET note = note WHERE id > 40 \; UPDATE twin_par SET v = v WHERE id > 40 \;
         UPDATE twin_kid SET note = note WHERE id > 40 \; SET CONSTRAINTS ALL IMMEDIATE \;
         TRUNCATE twin_log, twin_kid_log;
\o
\c
BEGIN;
INSERT INTO twin VALUES (100, 7, 'i') \; UPDATE twin SET qty = qty + 1 WHERE id = 15;
SELECT count(*) FILTER (WHERE new_twice IS NOT NULL OR old_twice IS NOT NULL) || ' ' || count(*) FILTER (WHERE new_thrice IS NOT NULL)
      FROM twin_log WHERE ev LIKE 'after %';
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (100, 7, 'i') RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (100, 7, 'i') RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin (id, qty, note) VALUES (101, 1, 'bump') RETURNING id, qty, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop (id, qty, note) VALUES (101, 1, 'bump') RETURNING id, qty, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin (id, qty, note) SELECT k, k, 's' FROM generate_series(102, 104) k;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop (id, qty, note) SELECT k, k, 's' FROM generate_series(102, 104) k;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 15 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 45 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 45 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'bump' WHERE id IN (16, 44) RETURNING id, qty, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET note = 'bump' WHERE id IN (16, 44) RETURNING id, qty, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'u' WHERE id IN (17, 46);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET note = 'u' WHERE id IN (17, 46);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id IN (18, 47) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop WHERE id IN (18, 47) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (19, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (19, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (48, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = twin.qty + excluded.qty WHERE twin.twice > 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (48, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = shop.qty + excluded.qty WHERE shop.twice > 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (37, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 1 WHERE twin.twice < 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (37, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 1 WHERE shop.twice < 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (300, 1, 'y') ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (300, 1, 'y') ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (20, 1, 'y'), (301, 2, 'z') ON CONFLICT (id) DO NOTHING RETURNING id, twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (20, 1, 'y'), (301, 2, 'z') ON CONFLICT (id) DO NOTHING RETURNING id, twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (28, 1, 'x') ON CONFLICT (id) DO UPDATE SET (qty, note) = (SELECT 5, 'q') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (28, 1, 'x') ON CONFLICT (id) DO UPDATE SET (qty, note) = (SELECT 5, 'q') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (54, 1, 'x'), (305, 2, 'z') ON CONFLICT (id) DO UPDATE SET (qty) = (SELECT 6) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (54, 1, 'x'), (305, 2, 'z') ON CONFLICT (id) DO UPDATE SET (qty) = (SELECT 6) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin AS excluded VALUES (29, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 7 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop AS excluded VALUES (29, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 7 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (21), (49), (302)) v(id) ON twin.id = v.id WHEN MATCHED AND twin.id = 21 THEN UPDATE SET qty = qty + 1 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), twin.id, twin.twice, twin.thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop USING (VALUES (21), (49), (302)) v(id) ON shop.id = v.id WHEN MATCHED AND shop.id = 21 THEN UPDATE SET qty = qty + 1 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), shop.id, shop.twice, shop.thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (8), (200)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin SET qty = 0 WHERE id IN (22, 50) RETURNING id, twice, thrice) SELECT * FROM u ORDER BY id;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH u AS (UPDATE shop SET qty = 0 WHERE id IN (22, 50) RETURNING id, twice, thrice) SELECT * FROM u ORDER BY id;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin WHERE id = 23 RETURNING twice, thrice) SELECT * FROM d;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH d AS (DELETE FROM shop WHERE id = 23 RETURNING twice, thrice) SELECT * FROM d;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH i AS (INSERT INTO twin VALUES (303, 4, 'w') RETURNING twice, thrice) SELECT * FROM i;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH i AS (INSERT INTO shop VALUES (303, 4, 'w') RETURNING twice, thrice) SELECT * FROM i;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET id = id + 1000 WHERE id IN (24, 51) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET id = id + 1000 WHERE id IN (24, 51) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
COPY twin (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_v SET qty = qty + 1 WHERE id IN (25, 52) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_v SET qty = qty + 1 WHERE id IN (25, 52) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_v (id, qty, note) VALUES (304, 5, 'v') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_v (id, qty, note) VALUES (304, 5, 'v') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_v WHERE id = 26 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop_v WHERE id = 26 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
TRUNCATE twin;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
TRUNCATE shop;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id IN (27, 53) \; SET CONSTRAINTS ALL IMMEDIATE;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id IN (27, 53) \; SET CONSTRAINTS ALL IMMEDIATE;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_par WHERE id IN (5, 55);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop_par WHERE id IN (5, 55);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_par SET id = id + 100 WHERE id IN (6, 56);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_par SET id = id + 100 WHERE id IN (6, 56);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_kid SET qty = qty + 1 WHERE id IN (7, 57) RETURNING twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_kid SET qty = qty + 1 WHERE id IN (7, 57) RETURNING twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (8, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_kid VALUES (8, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (58, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = twin_kid.qty + 1 WHERE twin_kid.twice > 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_kid VALUES (58, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = shop_kid.qty + 1 WHERE shop_kid.twice > 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (100, 9, 'x'), (9, 1, 'y') ON CONFLICT (id) DO NOTHING RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_kid VALUES (100, 9, 'x'), (9, 1, 'y') ON CONFLICT (id) DO NOTHING RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (100, 7, 'i') RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (100, 7, 'i') RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin (id, qty, note) VALUES (101, 1, 'bump') RETURNING id, qty, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop (id, qty, note) VALUES (101, 1, 'bump') RETURNING id, qty, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin (id, qty, note) SELECT k, k, 's' FROM generate_series(102, 104) k;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop (id, qty, note) SELECT k, k, 's' FROM generate_series(102, 104) k;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 15 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 15 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 45 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 45 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'bump' WHERE id IN (16, 44) RETURNING id, qty, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET note = 'bump' WHERE id IN (16, 44) RETURNING id, qty, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'u' WHERE id IN (17, 46);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET note = 'u' WHERE id IN (17, 46);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id IN (18, 47) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop WHERE id IN (18, 47) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (19, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (19, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (48, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = twin.qty + excluded.qty WHERE twin.twice > 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (48, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = shop.qty + excluded.qty WHERE shop.twice > 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (37, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 1 WHERE twin.twice < 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (37, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 1 WHERE shop.twice < 0 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (300, 1, 'y') ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (300, 1, 'y') ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (20, 1, 'y'), (301, 2, 'z') ON CONFLICT (id) DO NOTHING RETURNING id, twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (20, 1, 'y'), (301, 2, 'z') ON CONFLICT (id) DO NOTHING RETURNING id, twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (28, 1, 'x') ON CONFLICT (id) DO UPDATE SET (qty, note) = (SELECT 5, 'q') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (28, 1, 'x') ON CONFLICT (id) DO UPDATE SET (qty, note) = (SELECT 5, 'q') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (54, 1, 'x'), (305, 2, 'z') ON CONFLICT (id) DO UPDATE SET (qty) = (SELECT 6) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (54, 1, 'x'), (305, 2, 'z') ON CONFLICT (id) DO UPDATE SET (qty) = (SELECT 6) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin AS excluded VALUES (29, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 7 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop AS excluded VALUES (29, 1, 'x') ON CONFLICT (id) DO UPDATE SET qty = 7 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (21), (49), (302)) v(id) ON twin.id = v.id WHEN MATCHED AND twin.id = 21 THEN UPDATE SET qty = qty + 1 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), twin.id, twin.twice, twin.thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop USING (VALUES (21), (49), (302)) v(id) ON shop.id = v.id WHEN MATCHED AND shop.id = 21 THEN UPDATE SET qty = qty + 1 WHEN MATCHED THEN DELETE WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), shop.id, shop.twice, shop.thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (8), (200)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin SET qty = 0 WHERE id IN (22, 50) RETURNING id, twice, thrice) SELECT * FROM u ORDER BY id;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH u AS (UPDATE shop SET qty = 0 WHERE id IN (22, 50) RETURNING id, twice, thrice) SELECT * FROM u ORDER BY id;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin WHERE id = 23 RETURNING twice, thrice) SELECT * FROM d;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH d AS (DELETE FROM shop WHERE id = 23 RETURNING twice, thrice) SELECT * FROM d;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
WITH i AS (INSERT INTO twin VALUES (303, 4, 'w') RETURNING twice, thrice) SELECT * FROM i;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH i AS (INSERT INTO shop VALUES (303, 4, 'w') RETURNING twice, thrice) SELECT * FROM i;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET id = id + 1000 WHERE id IN (24, 51) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET id = id + 1000 WHERE id IN (24, 51) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
COPY twin (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
COPY shop (id, qty, note) FROM PROGRAM 'echo 400,9,c' WITH (FORMAT csv);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_v SET qty = qty + 1 WHERE id IN (25, 52) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_v SET qty = qty + 1 WHERE id IN (25, 52) RETURNING id, twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_v (id, qty, note) VALUES (304, 5, 'v') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_v (id, qty, note) VALUES (304, 5, 'v') RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_v WHERE id = 26 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop_v WHERE id = 26 RETURNING twice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
TRUNCATE twin;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
TRUNCATE shop;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id IN (27, 53) \; SET CONSTRAINTS ALL IMMEDIATE;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id IN (27, 53) \; SET CONSTRAINTS ALL IMMEDIATE;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_par WHERE id IN (5, 55);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop_par WHERE id IN (5, 55);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_par SET id = id + 100 WHERE id IN (6, 56);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_par SET id = id + 100 WHERE id IN (6, 56);
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
UPDATE twin_kid SET qty = qty + 1 WHERE id IN (7, 57) RETURNING twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_kid SET qty = qty + 1 WHERE id IN (7, 57) RETURNING twice, thrice \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (8, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_kid VALUES (8, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = excluded.qty RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (58, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = twin_kid.qty + 1 WHERE twin_kid.twice > 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_kid VALUES (58, 9, 'x') ON CONFLICT (id) DO UPDATE SET qty = shop_kid.qty + 1 WHERE shop_kid.twice > 0 RETURNING twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_kid VALUES (100, 9, 'x'), (9, 1, 'y') ON CONFLICT (id) DO NOTHING RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM twin_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_kid VALUES (100, 9, 'x'), (9, 1, 'y') ON CONFLICT (id) DO NOTHING RETURNING id, twice, thrice;
SELECT ev, old_qty, new_qty, old_twice, new_twice, old_thrice, new_thrice FROM shop_kid_log ORDER BY ev, 2, 3, 4, 5, 6, 7;
ROLLBACK;
\c
SET client_min_messages = warning;
DROP VIEW shop_v, twin_v;
DROP TABLE shop_log, shop_kid_log, twin, twin_log, twin_par, twin_kid, twin_kid_log, shop, shop_par, shop_kid;
DROP SEQUENCE IF EXISTS shop_log_n_seq, shop_kid_log_n_seq, twin_log_n_seq, twin_kid_log_n_seq;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_seen(), shop_assign(), shop_updated(), shop_inserted(), shop_deleted(), shop_statement(), shop_kid_seen(), twin_seen(), twin_assign(), twin_updated(), twin_inserted(), twin_deleted(), twin_statement(), twin_kid_seen();
