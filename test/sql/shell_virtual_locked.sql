\set VERBOSITY sqlstate
\c
\o /dev/null
CREATE EXTENSION pg_rowbranch \; CREATE TABLE shop (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO shop SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE twin (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO twin SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE shop_t (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO shop_t SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE twin_t (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO twin_t SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE shop_w (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO shop_w SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE twin_w (id int PRIMARY KEY, qty int, note text, twice int GENERATED ALWAYS AS (qty * 2) VIRTUAL,
  label text COLLATE "C" GENERATED ALWAYS AS (note || ':' || qty) VIRTUAL) \;
INSERT INTO twin_w SELECT k, k + 2, 'n' FROM generate_series(1, 60) k \; CREATE TABLE shop_t_log (op text, old_twice int, new_twice int, old_label text, new_label text) \;
CREATE FUNCTION shop_t_trg() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_t_log VALUES (TG_WHEN || ' ' || TG_OP,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.twice END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.twice END,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.label END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.label END);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$ \;
CREATE TRIGGER shop_t_b BEFORE INSERT OR UPDATE OR DELETE ON shop_t FOR EACH ROW EXECUTE FUNCTION shop_t_trg() \;
CREATE TRIGGER shop_t_a AFTER INSERT OR UPDATE OR DELETE ON shop_t FOR EACH ROW EXECUTE FUNCTION shop_t_trg() \; CREATE TABLE twin_t_log (op text, old_twice int, new_twice int, old_label text, new_label text) \;
CREATE FUNCTION twin_t_trg() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_t_log VALUES (TG_WHEN || ' ' || TG_OP,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.twice END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.twice END,
    CASE WHEN TG_OP <> 'INSERT' THEN OLD.label END, CASE WHEN TG_OP <> 'DELETE' THEN NEW.label END);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$ \;
CREATE TRIGGER twin_t_b BEFORE INSERT OR UPDATE OR DELETE ON twin_t FOR EACH ROW EXECUTE FUNCTION twin_t_trg() \;
CREATE TRIGGER twin_t_a AFTER INSERT OR UPDATE OR DELETE ON twin_t FOR EACH ROW EXECUTE FUNCTION twin_t_trg() \; CREATE TABLE shop_w_log (op text) \;
CREATE FUNCTION shop_w_when() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO shop_w_log VALUES (TG_ARGV[0]);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$ \;
CREATE TRIGGER shop_w_1 AFTER UPDATE ON shop_w FOR EACH ROW WHEN (NEW.twice > 30 AND OLD.twice < 30) EXECUTE FUNCTION shop_w_when('after update, new twice over 30, old under') \;
CREATE TRIGGER shop_w_2 BEFORE UPDATE ON shop_w FOR EACH ROW WHEN (OLD.twice > 20) EXECUTE FUNCTION shop_w_when('before update, old twice over 20') \;
CREATE TRIGGER shop_w_3 AFTER UPDATE ON shop_w FOR EACH ROW WHEN (NEW.twice IS NULL) EXECUTE FUNCTION shop_w_when('after update, new twice null') \;
CREATE TRIGGER shop_w_4 AFTER UPDATE ON shop_w FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.* AND NEW IS NOT NULL) EXECUTE FUNCTION shop_w_when('after update, whole new row not null') \;
CREATE TRIGGER shop_w_5 BEFORE DELETE ON shop_w FOR EACH ROW WHEN (OLD.label = 'n:9') EXECUTE FUNCTION shop_w_when('before delete, old label n:9') \;
CREATE TRIGGER shop_w_6 AFTER INSERT ON shop_w FOR EACH ROW WHEN (NEW.twice = 14 AND NEW.label = 'i:7') EXECUTE FUNCTION shop_w_when('after insert, new twice 14') \;
CREATE TRIGGER shop_w_7 AFTER DELETE ON shop_w FOR EACH ROW WHEN (OLD IS NOT NULL) EXECUTE FUNCTION shop_w_when('after delete, whole old row not null') \; CREATE TABLE twin_w_log (op text) \;
CREATE FUNCTION twin_w_when() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
  INSERT INTO twin_w_log VALUES (TG_ARGV[0]);
  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$ \;
CREATE TRIGGER twin_w_1 AFTER UPDATE ON twin_w FOR EACH ROW WHEN (NEW.twice > 30 AND OLD.twice < 30) EXECUTE FUNCTION twin_w_when('after update, new twice over 30, old under') \;
CREATE TRIGGER twin_w_2 BEFORE UPDATE ON twin_w FOR EACH ROW WHEN (OLD.twice > 20) EXECUTE FUNCTION twin_w_when('before update, old twice over 20') \;
CREATE TRIGGER twin_w_3 AFTER UPDATE ON twin_w FOR EACH ROW WHEN (NEW.twice IS NULL) EXECUTE FUNCTION twin_w_when('after update, new twice null') \;
CREATE TRIGGER twin_w_4 AFTER UPDATE ON twin_w FOR EACH ROW WHEN (OLD.* IS DISTINCT FROM NEW.* AND NEW IS NOT NULL) EXECUTE FUNCTION twin_w_when('after update, whole new row not null') \;
CREATE TRIGGER twin_w_5 BEFORE DELETE ON twin_w FOR EACH ROW WHEN (OLD.label = 'n:9') EXECUTE FUNCTION twin_w_when('before delete, old label n:9') \;
CREATE TRIGGER twin_w_6 AFTER INSERT ON twin_w FOR EACH ROW WHEN (NEW.twice = 14 AND NEW.label = 'i:7') EXECUTE FUNCTION twin_w_when('after insert, new twice 14') \;
CREATE TRIGGER twin_w_7 AFTER DELETE ON twin_w FOR EACH ROW WHEN (OLD IS NOT NULL) EXECUTE FUNCTION twin_w_when('after delete, whole old row not null') \; CREATE TABLE shop_z (id int PRIMARY KEY, qty int, note text) \; INSERT INTO shop_z SELECT k, k % 4, 'n' FROM generate_series(1, 60) k \; CREATE TABLE twin_z (id int PRIMARY KEY, qty int, note text) \; INSERT INTO twin_z SELECT k, k % 4, 'n' FROM generate_series(1, 60) k \; SELECT rowbranch.enable('shop') \; SELECT rowbranch.enable('shop_t') \; SELECT rowbranch.enable('shop_w') \; SELECT rowbranch.enable('shop_z') \;
  SELECT rowbranch.create_branch('f');
\o
\c
SELECT count(*) FROM rowbranch.enabled;
\c
\o /dev/null
SET rowbranch.branch = 'f' \; UPDATE shop SET note = note WHERE id > 40 \; UPDATE shop_t SET note = note WHERE id > 40 \;
       UPDATE shop_w SET note = note WHERE id > 40 \; TRUNCATE shop_t_log, shop_w_log;
\o
\c
\o /dev/null
UPDATE twin SET note = note WHERE id > 40 \; UPDATE twin_t SET note = note WHERE id > 40 \;
       UPDATE twin_w SET note = note WHERE id > 40 \; TRUNCATE twin_t_log, twin_w_log;
\o
\c
\o /dev/null
SET rowbranch.branch = 'f' \; UPDATE shop_z SET note = note WHERE id > 40 \; RESET rowbranch.branch \;
       UPDATE twin_z SET note = note WHERE id > 40 \;
       ALTER TABLE shop_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL \;
       ALTER TABLE twin_z ADD COLUMN per int GENERATED ALWAYS AS (100 / qty) VIRTUAL;
\o
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 3 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 3 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT twice FROM twin WHERE id IN (4, 5) ORDER BY id FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT twice FROM shop WHERE id IN (4, 5) ORDER BY id FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice + 1 FROM twin WHERE twice = 16 FOR NO KEY UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, twice + 1 FROM shop WHERE twice = 16 FOR NO KEY UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT t.twice, t.note FROM twin t WHERE t.id = 7 FOR KEY SHARE OF t;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT t.twice, t.note FROM shop t WHERE t.id = 7 FOR KEY SHARE OF t;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 8 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 8 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 9 FOR UPDATE NOWAIT;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 9 FOR UPDATE NOWAIT;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice, label FROM twin WHERE id = 45 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty, twice, label FROM shop WHERE id = 45 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT label FROM twin WHERE label = 'n:12' FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT label FROM shop WHERE label = 'n:12' FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice FROM twin WHERE id IN (15, 16) ORDER BY twice DESC FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, twice FROM shop WHERE id IN (15, 16) ORDER BY twice DESC FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice FROM twin ORDER BY twice DESC LIMIT 2 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, twice FROM shop ORDER BY twice DESC LIMIT 2 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT s.id, s.twice, s.label FROM twin s JOIN (VALUES (17)) v(id) ON v.id = s.id FOR UPDATE OF s;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT s.id, s.twice, s.label FROM shop s JOIN (VALUES (17)) v(id) ON v.id = s.id FOR UPDATE OF s;
ROLLBACK;
\c
BEGIN;
SELECT (SELECT twice FROM twin WHERE id = 18 FOR UPDATE);
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT (SELECT twice FROM shop WHERE id = 18 FOR UPDATE);
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin WHERE twice IN (SELECT 40) FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id FROM shop WHERE twice IN (SELECT 40) FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM twin WHERE twice > 100 FOR UPDATE) x;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM shop WHERE twice > 100 FOR UPDATE) x;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 10;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 10;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (100, 7, 'i') RETURNING id, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (100, 7, 'i') RETURNING id, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 3 RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 3 RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 45 RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 45 RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 4 RETURNING old.twice, new.twice, old.label, new.label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 4 RETURNING old.twice, new.twice, old.label, new.label;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id = 5 RETURNING id, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop WHERE id = 5 RETURNING id, twice, label;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id = 46 RETURNING old.twice, new.twice;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop WHERE id = 46 RETURNING old.twice, new.twice;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin.qty + excluded.qty RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop.qty + excluded.qty RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (47, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note || twin.twice || excluded.twice RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (47, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note || shop.twice || excluded.twice RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (7, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = 'w' WHERE twin.twice = 18 RETURNING id, twice;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop VALUES (7, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = 'w' WHERE shop.twice = 18 RETURNING id, twice;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (8), (200)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), twin.id, twin.twice, twin.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), shop.id, shop.twice, shop.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (9)) v(id) ON twin.id = v.id AND twin.twice = 22 WHEN MATCHED THEN DELETE RETURNING twin.twice;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop USING (VALUES (9)) v(id) ON shop.id = v.id AND shop.twice = 22 WHEN MATCHED THEN DELETE RETURNING shop.twice;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'c' WHERE twice = 24 RETURNING id, twice;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET note = 'c' WHERE twice = 24 RETURNING id, twice;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE twice = 26 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop WHERE twice = 26 RETURNING id;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'd' WHERE label = 'n:50' RETURNING id, label;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop SET note = 'd' WHERE label = 'n:50' RETURNING id, label;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin SET qty = 0 WHERE id = 14 RETURNING twice, label) SELECT * FROM u;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH u AS (UPDATE shop SET qty = 0 WHERE id = 14 RETURNING twice, label) SELECT * FROM u;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin WHERE id = 48 RETURNING twice) SELECT * FROM d;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH d AS (DELETE FROM shop WHERE id = 48 RETURNING twice) SELECT * FROM d;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id IN (7, 8) ORDER BY id FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id FROM shop_z WHERE id IN (7, 8) ORDER BY id FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT note FROM twin_z WHERE id = 12 FOR NO KEY UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT note FROM shop_z WHERE id = 12 FOR NO KEY UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 16 FOR KEY SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 16 FOR KEY SHARE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id = 20 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id FROM shop_z WHERE id = 20 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 44 FOR UPDATE NOWAIT;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 44 FOR UPDATE NOWAIT;
ROLLBACK;
\c
BEGIN;
SELECT id, per FROM twin_z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, per FROM shop_z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, per FROM twin_z WHERE id = 24 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, per FROM shop_z WHERE id = 24 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 52;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 52;
ROLLBACK;
\c
BEGIN;
SELECT id, CASE WHEN qty = 0 THEN -1 ELSE per END FROM twin_z WHERE id IN (3, 4, 43, 44) ORDER BY id FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id, CASE WHEN qty = 0 THEN -1 ELSE per END FROM shop_z WHERE id IN (3, 4, 43, 44) ORDER BY id FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE qty <> 0 AND per > 40 AND id < 12 ORDER BY id FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id FROM shop_z WHERE qty <> 0 AND per > 40 AND id < 12 ORDER BY id FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id < 10 ORDER BY per FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT id FROM shop_z WHERE id < 10 ORDER BY per FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z FROM twin_z z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT z FROM shop_z z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z FROM twin_z z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT z FROM shop_z z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z.id FROM twin_z z JOIN (VALUES (8), (9)) v(id) ON v.id = z.id ORDER BY z.id FOR UPDATE OF z;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT z.id FROM shop_z z JOIN (VALUES (8), (9)) v(id) ON v.id = z.id ORDER BY z.id FOR UPDATE OF z;
ROLLBACK;
\c
BEGIN;
SELECT (SELECT qty FROM twin_z WHERE id = 12 FOR UPDATE);
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT (SELECT qty FROM shop_z WHERE id = 12 FOR UPDATE);
ROLLBACK;
\c
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM twin_z WHERE id > 30 FOR UPDATE) x;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM shop_z WHERE id > 30 FOR UPDATE) x;
ROLLBACK;
\c
BEGIN;
UPDATE twin_t SET qty = qty + 1 WHERE id = 3;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_t SET qty = qty + 1 WHERE id = 3;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
UPDATE twin_t SET qty = qty + 1 WHERE id = 45;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_t SET qty = qty + 1 WHERE id = 45;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_t WHERE id = 5;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop_t WHERE id = 5;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_t VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_t.qty + excluded.qty;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_t VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_t.qty + excluded.qty;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_t VALUES (100, 7, 'i');
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_t VALUES (100, 7, 'i');
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin_t USING (VALUES (8), (200)) v(id) ON twin_t.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop_t USING (VALUES (8), (200)) v(id) ON shop_t.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_t SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH u AS (UPDATE shop_t SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 1 WHERE id = 3;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_w SET qty = qty + 1 WHERE id = 3;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 1 WHERE id = 45;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_w SET qty = qty + 1 WHERE id = 45;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_w WHERE id = 5;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop_w WHERE id = 5;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_w.qty + excluded.qty;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_w VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_w.qty + excluded.qty;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (100, 7, 'i');
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_w VALUES (100, 7, 'i');
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin_w USING (VALUES (8), (200)) v(id) ON twin_w.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
MERGE INTO shop_w USING (VALUES (8), (200)) v(id) ON shop_w.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_w SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH u AS (UPDATE shop_w SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 10 WHERE id IN (10, 12, 13);
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_w SET qty = qty + 10 WHERE id IN (10, 12, 13);
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET note = 'x' WHERE id = 50;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE shop_w SET note = 'x' WHERE id = 50;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_w WHERE id IN (7, 9);
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
DELETE FROM shop_w WHERE id IN (7, 9);
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin_w WHERE id IN (7, 9) RETURNING id) SELECT count(*) FROM d;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH d AS (DELETE FROM shop_w WHERE id IN (7, 9) RETURNING id) SELECT count(*) FROM d;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_w SET qty = qty + 10 WHERE id IN (10, 12) RETURNING id) SELECT count(*) FROM u;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
WITH u AS (UPDATE shop_w SET qty = qty + 10 WHERE id IN (10, 12) RETURNING id) SELECT count(*) FROM u;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (12, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_w.qty + 10;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'main';
BEGIN;
INSERT INTO shop_w VALUES (12, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_w.qty + 10;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 3 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 3 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT twice FROM twin WHERE id IN (4, 5) ORDER BY id FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT twice FROM shop WHERE id IN (4, 5) ORDER BY id FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice + 1 FROM twin WHERE twice = 16 FOR NO KEY UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, twice + 1 FROM shop WHERE twice = 16 FOR NO KEY UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT t.twice, t.note FROM twin t WHERE t.id = 7 FOR KEY SHARE OF t;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT t.twice, t.note FROM shop t WHERE t.id = 7 FOR KEY SHARE OF t;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 8 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 8 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 9 FOR UPDATE NOWAIT;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 9 FOR UPDATE NOWAIT;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice, label FROM twin WHERE id = 45 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty, twice, label FROM shop WHERE id = 45 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT label FROM twin WHERE label = 'n:12' FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT label FROM shop WHERE label = 'n:12' FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice FROM twin WHERE id IN (15, 16) ORDER BY twice DESC FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, twice FROM shop WHERE id IN (15, 16) ORDER BY twice DESC FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, twice FROM twin ORDER BY twice DESC LIMIT 2 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, twice FROM shop ORDER BY twice DESC LIMIT 2 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT s.id, s.twice, s.label FROM twin s JOIN (VALUES (17)) v(id) ON v.id = s.id FOR UPDATE OF s;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT s.id, s.twice, s.label FROM shop s JOIN (VALUES (17)) v(id) ON v.id = s.id FOR UPDATE OF s;
ROLLBACK;
\c
BEGIN;
SELECT (SELECT twice FROM twin WHERE id = 18 FOR UPDATE);
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT (SELECT twice FROM shop WHERE id = 18 FOR UPDATE);
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin WHERE twice IN (SELECT 40) FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id FROM shop WHERE twice IN (SELECT 40) FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM twin WHERE twice > 100 FOR UPDATE) x;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM shop WHERE twice > 100 FOR UPDATE) x;
ROLLBACK;
\c
BEGIN;
SELECT id, qty, twice FROM twin WHERE id = 10;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty, twice FROM shop WHERE id = 10;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (100, 7, 'i') RETURNING id, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (100, 7, 'i') RETURNING id, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 3 RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 3 RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 45 RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 45 RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET qty = qty + 1 WHERE id = 4 RETURNING old.twice, new.twice, old.label, new.label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET qty = qty + 1 WHERE id = 4 RETURNING old.twice, new.twice, old.label, new.label;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id = 5 RETURNING id, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop WHERE id = 5 RETURNING id, twice, label;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE id = 46 RETURNING old.twice, new.twice;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop WHERE id = 46 RETURNING old.twice, new.twice;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin.qty + excluded.qty RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop.qty + excluded.qty RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (47, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note || twin.twice || excluded.twice RETURNING id, qty, twice, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (47, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = excluded.note || shop.twice || excluded.twice RETURNING id, qty, twice, label;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin VALUES (7, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = 'w' WHERE twin.twice = 18 RETURNING id, twice;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop VALUES (7, 1, 'u') ON CONFLICT (id) DO UPDATE SET note = 'w' WHERE shop.twice = 18 RETURNING id, twice;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (8), (200)) v(id) ON twin.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), twin.id, twin.twice, twin.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop USING (VALUES (8), (200)) v(id) ON shop.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm') RETURNING merge_action(), shop.id, shop.twice, shop.label \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
ROLLBACK;
\c
BEGIN;
MERGE INTO twin USING (VALUES (9)) v(id) ON twin.id = v.id AND twin.twice = 22 WHEN MATCHED THEN DELETE RETURNING twin.twice;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop USING (VALUES (9)) v(id) ON shop.id = v.id AND shop.twice = 22 WHEN MATCHED THEN DELETE RETURNING shop.twice;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'c' WHERE twice = 24 RETURNING id, twice;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET note = 'c' WHERE twice = 24 RETURNING id, twice;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin WHERE twice = 26 RETURNING id;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop WHERE twice = 26 RETURNING id;
ROLLBACK;
\c
BEGIN;
UPDATE twin SET note = 'd' WHERE label = 'n:50' RETURNING id, label;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop SET note = 'd' WHERE label = 'n:50' RETURNING id, label;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin SET qty = 0 WHERE id = 14 RETURNING twice, label) SELECT * FROM u;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH u AS (UPDATE shop SET qty = 0 WHERE id = 14 RETURNING twice, label) SELECT * FROM u;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin WHERE id = 48 RETURNING twice) SELECT * FROM d;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH d AS (DELETE FROM shop WHERE id = 48 RETURNING twice) SELECT * FROM d;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id IN (7, 8) ORDER BY id FOR SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id FROM shop_z WHERE id IN (7, 8) ORDER BY id FOR SHARE;
ROLLBACK;
\c
BEGIN;
SELECT note FROM twin_z WHERE id = 12 FOR NO KEY UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT note FROM shop_z WHERE id = 12 FOR NO KEY UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 16 FOR KEY SHARE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 16 FOR KEY SHARE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id = 20 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id FROM shop_z WHERE id = 20 FOR UPDATE SKIP LOCKED;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 44 FOR UPDATE NOWAIT;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 44 FOR UPDATE NOWAIT;
ROLLBACK;
\c
BEGIN;
SELECT id, per FROM twin_z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, per FROM shop_z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, per FROM twin_z WHERE id = 24 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, per FROM shop_z WHERE id = 24 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id, qty FROM twin_z WHERE id = 52;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, qty FROM shop_z WHERE id = 52;
ROLLBACK;
\c
BEGIN;
SELECT id, CASE WHEN qty = 0 THEN -1 ELSE per END FROM twin_z WHERE id IN (3, 4, 43, 44) ORDER BY id FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id, CASE WHEN qty = 0 THEN -1 ELSE per END FROM shop_z WHERE id IN (3, 4, 43, 44) ORDER BY id FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE qty <> 0 AND per > 40 AND id < 12 ORDER BY id FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id FROM shop_z WHERE qty <> 0 AND per > 40 AND id < 12 ORDER BY id FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT id FROM twin_z WHERE id < 10 ORDER BY per FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT id FROM shop_z WHERE id < 10 ORDER BY per FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z FROM twin_z z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT z FROM shop_z z WHERE id = 5 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z FROM twin_z z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT z FROM shop_z z WHERE id = 4 FOR UPDATE;
ROLLBACK;
\c
BEGIN;
SELECT z.id FROM twin_z z JOIN (VALUES (8), (9)) v(id) ON v.id = z.id ORDER BY z.id FOR UPDATE OF z;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT z.id FROM shop_z z JOIN (VALUES (8), (9)) v(id) ON v.id = z.id ORDER BY z.id FOR UPDATE OF z;
ROLLBACK;
\c
BEGIN;
SELECT (SELECT qty FROM twin_z WHERE id = 12 FOR UPDATE);
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT (SELECT qty FROM shop_z WHERE id = 12 FOR UPDATE);
ROLLBACK;
\c
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM twin_z WHERE id > 30 FOR UPDATE) x;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
SELECT count(*) FROM (SELECT 1 FROM shop_z WHERE id > 30 FOR UPDATE) x;
ROLLBACK;
\c
BEGIN;
UPDATE twin_t SET qty = qty + 1 WHERE id = 3;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_t SET qty = qty + 1 WHERE id = 3;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
UPDATE twin_t SET qty = qty + 1 WHERE id = 45;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_t SET qty = qty + 1 WHERE id = 45;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_t WHERE id = 5;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop_t WHERE id = 5;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_t VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_t.qty + excluded.qty;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_t VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_t.qty + excluded.qty;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_t VALUES (100, 7, 'i');
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_t VALUES (100, 7, 'i');
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin_t USING (VALUES (8), (200)) v(id) ON twin_t.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop_t USING (VALUES (8), (200)) v(id) ON shop_t.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_t SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, old_twice, new_twice, old_label, new_label FROM twin_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH u AS (UPDATE shop_t SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, old_twice, new_twice, old_label, new_label FROM shop_t_log ORDER BY 1, 2, 3;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 1 WHERE id = 3;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_w SET qty = qty + 1 WHERE id = 3;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 1 WHERE id = 45;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_w SET qty = qty + 1 WHERE id = 45;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_w WHERE id = 5;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop_w WHERE id = 5;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_w.qty + excluded.qty;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_w VALUES (6, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_w.qty + excluded.qty;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (100, 7, 'i');
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_w VALUES (100, 7, 'i');
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
MERGE INTO twin_w USING (VALUES (8), (200)) v(id) ON twin_w.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
MERGE INTO shop_w USING (VALUES (8), (200)) v(id) ON shop_w.id = v.id WHEN MATCHED THEN UPDATE SET qty = qty + 1 WHEN NOT MATCHED THEN INSERT VALUES (v.id, 3, 'm');
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_w SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH u AS (UPDATE shop_w SET qty = 0 WHERE id = 14 RETURNING twice) SELECT * FROM u;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET qty = qty + 10 WHERE id IN (10, 12, 13);
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_w SET qty = qty + 10 WHERE id IN (10, 12, 13);
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
UPDATE twin_w SET note = 'x' WHERE id = 50;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE shop_w SET note = 'x' WHERE id = 50;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
DELETE FROM twin_w WHERE id IN (7, 9);
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
DELETE FROM shop_w WHERE id IN (7, 9);
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH d AS (DELETE FROM twin_w WHERE id IN (7, 9) RETURNING id) SELECT count(*) FROM d;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH d AS (DELETE FROM shop_w WHERE id IN (7, 9) RETURNING id) SELECT count(*) FROM d;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
WITH u AS (UPDATE twin_w SET qty = qty + 10 WHERE id IN (10, 12) RETURNING id) SELECT count(*) FROM u;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
WITH u AS (UPDATE shop_w SET qty = qty + 10 WHERE id IN (10, 12) RETURNING id) SELECT count(*) FROM u;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
BEGIN;
INSERT INTO twin_w VALUES (12, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = twin_w.qty + 10;
SELECT op, count(*) FROM twin_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET rowbranch.branch = 'f';
BEGIN;
INSERT INTO shop_w VALUES (12, 1, 'u') ON CONFLICT (id) DO UPDATE SET qty = shop_w.qty + 10;
SELECT op, count(*) FROM shop_w_log GROUP BY op ORDER BY op;
ROLLBACK;
\c
SET client_min_messages = warning;
DROP TABLE twin, twin_t, twin_w, shop_t_log, twin_t_log, shop_w_log, twin_w_log, twin_z, shop, shop_t, shop_w, shop_z;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP FUNCTION shop_t_trg(), twin_t_trg(), shop_w_when(), twin_w_when();
