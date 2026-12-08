\set VERBOSITY sqlstate
\set SHOW_CONTEXT never
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_trigger_assigned;
CREATE DATABASE rb_trigger_assigned;
\c rb_trigger_assigned :"boot"
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END $$;
CREATE TABLE shop (id int PRIMARY KEY, note text);
INSERT INTO shop SELECT k FROM generate_series(1, 9) k;
CREATE TABLE stock (id int PRIMARY KEY);
INSERT INTO stock SELECT generate_series(1, 9);
CREATE TABLE kids (id int PRIMARY KEY, pid int REFERENCES shop, src int, late int REFERENCES shop DEFERRABLE INITIALLY DEFERRED, n int, note text, gen int GENERATED ALWAYS AS (src + 0) STORED REFERENCES shop);
INSERT INTO kids (id, pid, src, late) SELECT k, k, k, k FROM generate_series(1, 6) k;
CREATE TABLE slots (id int PRIMARY KEY, during int4range, a int, b int, active bool, at circle, note text, g int4range GENERATED ALWAYS AS (int4range(a, b)) STORED, EXCLUDE USING gist (during WITH &&) WHERE (active), EXCLUDE USING gist (g WITH &&), EXCLUDE USING gist ((circle(center(at), 1)) WITH &&));
INSERT INTO slots (id, during, a, b, active, at) SELECT k, int4range(k * 10, k * 10 + 5), k * 10, k * 10 + 5, k < 6, circle(point(k * 10, 0), 1) FROM generate_series(1, 6) k;
CREATE TABLE later (id int PRIMARY KEY, during int4range, note text, EXCLUDE USING gist (during WITH &&) DEFERRABLE);
INSERT INTO later (id, during) SELECT k, int4range(k * 10, k * 10 + 5) FROM generate_series(1, 6) k;
CREATE TABLE broken (id int PRIMARY KEY, pid int REFERENCES shop, was int, note text);
INSERT INTO broken (id, pid, was) SELECT k, k, 500 + k FROM generate_series(1, 9) k;
CREATE TABLE broken_late (LIKE broken INCLUDING ALL, FOREIGN KEY (pid) REFERENCES shop);
INSERT INTO broken_late SELECT * FROM broken;
CREATE TABLE broken_plain (LIKE broken INCLUDING ALL, FOREIGN KEY (pid) REFERENCES shop);
INSERT INTO broken_plain SELECT * FROM broken;
ALTER TABLE broken ADD FOREIGN KEY (was) REFERENCES shop NOT VALID;
ALTER TABLE broken_late ADD FOREIGN KEY (was) REFERENCES shop DEFERRABLE INITIALLY DEFERRED NOT VALID;
ALTER TABLE broken_plain ADD FOREIGN KEY (was) REFERENCES stock NOT VALID;
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON kids FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON slots FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON later FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON broken FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON broken_late FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE INSERT OR UPDATE ON broken_plain FOR EACH ROW EXECUTE FUNCTION assign();
\c
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids', 'slots', 'later', 'broken', 'broken_late', 'broken_plain']::regclass[]) t \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT rowbranch.create_branch('f');
\c
SELECT count(*) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'main';
UPDATE kids SET note = 'pid=99' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE kids SET note = 'src=99' WHERE id = 1;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN;
UPDATE kids SET note = 'late=99' WHERE id = 1;
SELECT late FROM kids WHERE id = 1;
COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
UPDATE kids SET note = CASE id WHEN 2 THEN 'pid=99' ELSE 'x' END WHERE id IN (2, 3);
\c
SET rowbranch.branch = 'main';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE kids SET note = CASE id WHEN 1 THEN 'pid=7' WHEN 2 THEN 'src=8' ELSE 'late=9' END WHERE id < 4 RETURNING id, pid, gen, late \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
UPDATE kids SET note = 'pid=99' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE slots SET note = 'during=[22,23)' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE slots SET note = 'during=[22,23)' WHERE id = 6;
UPDATE slots SET note = 'active=true' WHERE id = 6;
\c
SET rowbranch.branch = 'main';
UPDATE slots SET note = 'b=21' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE slots SET note = 'at=<(21,0),1>' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE later SET note = 'during=[22,23)' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE slots SET note = 'during=[300,301)' WHERE id = 3 RETURNING during;
UPDATE later SET note = 'during=[300,301)' WHERE id = 3 RETURNING during;
\c
SET rowbranch.branch = 'main';
BEGIN;
UPDATE kids SET note = 'n=5' WHERE id = 4;
SELECT n, coalesce(current_setting('rowbranch.checked_' || data_rel::oid, true), '') FROM kids, rowbranch.enabled WHERE id = 4 AND user_rel = 'kids'::regclass;
\c
SET rowbranch.branch = 'f';
UPDATE kids SET note = 'pid=99' WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE kids SET note = 'src=99' WHERE id = 1;
\c
\set VERBOSITY default
SET rowbranch.branch = 'f';
BEGIN;
UPDATE kids SET note = 'late=99' WHERE id = 1;
SELECT late FROM kids WHERE id = 1;
COMMIT;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'f';
UPDATE kids SET note = CASE id WHEN 2 THEN 'pid=99' ELSE 'x' END WHERE id IN (2, 3);
\c
SET rowbranch.branch = 'f';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE kids SET note = CASE id WHEN 1 THEN 'pid=7' WHEN 2 THEN 'src=8' ELSE 'late=9' END WHERE id < 4 RETURNING id, pid, gen, late \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
UPDATE kids SET note = 'pid=99' WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE slots SET note = 'during=[22,23)' WHERE id = 3;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE slots SET note = 'during=[22,23)' WHERE id = 6;
UPDATE slots SET note = 'active=true' WHERE id = 6;
\c
SET rowbranch.branch = 'f';
UPDATE slots SET note = 'b=21' WHERE id = 1;
\c
SET rowbranch.branch = 'f';
UPDATE slots SET note = 'at=<(21,0),1>' WHERE id = 3;
\c
SET rowbranch.branch = 'f';
UPDATE later SET note = 'during=[22,23)' WHERE id = 3;
\c
SET rowbranch.branch = 'f';
UPDATE slots SET note = 'during=[300,301)' WHERE id = 3 RETURNING during;
UPDATE later SET note = 'during=[300,301)' WHERE id = 3 RETURNING during;
\c
SET rowbranch.branch = 'f';
BEGIN;
UPDATE kids SET note = 'n=5' WHERE id = 4;
SELECT n, coalesce(current_setting('rowbranch.checked_' || data_rel::oid, true), '') FROM kids, rowbranch.enabled WHERE id = 4 AND user_rel = 'kids'::regclass;
\c
SET rowbranch.branch = 'f';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE broken SET note = CASE id WHEN 1 THEN 'pid=2' ELSE 'x' END WHERE id < 3 RETURNING id, pid, was \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO broken (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET note = 'x' RETURNING was;
\c
SET rowbranch.branch = 'f';
UPDATE broken SET note = CASE id WHEN 4 THEN 'was=600' ELSE 'pid=2' END WHERE id IN (4, 5);
\c
SET rowbranch.branch = 'f';
INSERT INTO broken (id, was) VALUES (20, 520);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM broken WHERE id = 6;
\o
\c
SET rowbranch.branch = 'f';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE broken_late SET note = CASE id WHEN 1 THEN 'pid=2' ELSE 'x' END WHERE id < 3 RETURNING id, pid, was \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO broken_late (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET note = 'x' RETURNING was;
\c
SET rowbranch.branch = 'f';
UPDATE broken_late SET note = CASE id WHEN 4 THEN 'was=600' ELSE 'pid=2' END WHERE id IN (4, 5);
\c
SET rowbranch.branch = 'f';
INSERT INTO broken_late (id, was) VALUES (20, 520);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM broken_late WHERE id = 6;
\o
\c
SET rowbranch.branch = 'f';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE broken_plain SET note = CASE id WHEN 1 THEN 'pid=2' ELSE 'x' END WHERE id < 3 RETURNING id, pid, was \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'f';
INSERT INTO broken_plain (id) VALUES (3) ON CONFLICT (id) DO UPDATE SET note = 'x' RETURNING was;
\c
SET rowbranch.branch = 'f';
UPDATE broken_plain SET note = CASE id WHEN 4 THEN 'was=600' ELSE 'pid=2' END WHERE id IN (4, 5);
\c
SET rowbranch.branch = 'f';
INSERT INTO broken_plain (id, was) VALUES (20, 520);
\c
SET client_min_messages = warning;
\o /dev/null
SET rowbranch.branch = 'f';
DELETE FROM broken_plain WHERE id = 6;
\o
\c
SELECT rowbranch.create_branch('g', 'f');
\c
SET rowbranch.branch = 'g';
INSERT INTO broken (id, was) VALUES (6, 506) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'g';
INSERT INTO broken_late (id, was) VALUES (6, 506) ON CONFLICT (id) DO NOTHING;
\c
SET rowbranch.branch = 'g';
INSERT INTO broken_plain (id, was) VALUES (6, 506) ON CONFLICT (id) DO NOTHING;
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_trigger_assigned_key;
CREATE DATABASE rb_trigger_assigned_key;
\c rb_trigger_assigned_key :"boot"
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END $$;
CREATE TABLE keyed (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO keyed SELECT k, k * 10, 'n' FROM generate_series(1, 12) k;
CREATE TABLE parts (a int, id numeric, note text, PRIMARY KEY (a, id));
INSERT INTO parts SELECT 1, k FROM generate_series(1, 4) k;
CREATE TABLE made (src int, note text, id int GENERATED ALWAYS AS (src * 10) STORED PRIMARY KEY);
INSERT INTO made SELECT k FROM generate_series(1, 4) k;
CREATE TABLE owner (id int PRIMARY KEY, note text);
INSERT INTO owner SELECT generate_series(1, 6);
CREATE TABLE fixed (id int PRIMARY KEY, pid int REFERENCES owner);
INSERT INTO fixed VALUES (1, 1);
CREATE TABLE follows (id int PRIMARY KEY, pid int REFERENCES owner ON UPDATE CASCADE ON DELETE CASCADE);
INSERT INTO follows VALUES (1, 2);
CREATE TABLE outside (id int PRIMARY KEY, pid int REFERENCES owner);
INSERT INTO outside VALUES (1, 3);
CREATE TABLE said (n serial, what text);
CREATE FUNCTION say() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO said (what) VALUES (concat_ws(' ', TG_OP, OLD.id, NEW.id, (SELECT count(*) FROM keyed))); RETURN NULL; END $$;
CREATE TRIGGER say AFTER INSERT OR UPDATE OR DELETE ON keyed FOR EACH ROW EXECUTE FUNCTION say();
\c
CREATE TRIGGER assign BEFORE UPDATE ON keyed FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE UPDATE ON parts FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE UPDATE ON made FOR EACH ROW EXECUTE FUNCTION assign();
\c
CREATE TRIGGER assign BEFORE UPDATE ON owner FOR EACH ROW EXECUTE FUNCTION assign();
\c
SELECT rowbranch.enable(t) FROM unnest(ARRAY['keyed', 'parts', 'made', 'owner', 'fixed', 'follows']::regclass[]) t \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT rowbranch.create_branch(b) FROM unnest(ARRAY['k', 'other']) b \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=2' WHERE id = 3;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=2' WHERE id = 3;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=30' WHERE id = 3 RETURNING id, code, note;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ',' ORDER BY id) FROM keyed;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=30' WHERE id = 4;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET code = 41 WHERE id = 4;
UPDATE keyed SET note = 'id=40' WHERE id = 4 RETURNING id, code;
SELECT count(*) FROM keyed WHERE id = 4;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=3' WHERE id = 5 RETURNING id;
UPDATE keyed SET note = 'id=4' WHERE id = 40 RETURNING id;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ',' ORDER BY id) FROM keyed;
\c
SET rowbranch.branch = 'main';
DELETE FROM keyed WHERE id = 6;
UPDATE keyed SET note = 'id=6' WHERE id = 7 RETURNING id, code;
\c
SET rowbranch.branch = 'main';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 8 THEN 'id=80' ELSE 'id=8' END WHERE id IN (8, 9) RETURNING id, code \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
SET enable_indexscan = off;
SET enable_bitmapscan = off;
UPDATE keyed SET note = CASE id WHEN 80 THEN 'id=9' ELSE 'id=80' END WHERE id IN (8, 80) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=90' WHERE id IN (10, 11);
\c
SET rowbranch.branch = 'main';
INSERT INTO keyed AS t VALUES (10, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=91' RETURNING id, code;
\c
SET rowbranch.branch = 'main';
INSERT INTO keyed AS t VALUES (11, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=12';
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'code=110' WHERE id = 12;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = 'id=3' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE keyed SET note = NULL WHERE id = 3;
UPDATE keyed SET note = 'code=777' WHERE id = 11;
ALTER TABLE keyed ENABLE TRIGGER assign;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id || ':' || code, ' ' ORDER BY id) FROM keyed;
\c
DELETE FROM said;
SET rowbranch.branch = 'main';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=15' ELSE 'id=1' END WHERE id < 3;
UPDATE keyed SET note = 'id=2' WHERE id = 15;
SELECT what FROM said ORDER BY n;
\c
SET rowbranch.branch = 'main';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=16' ELSE 'id=1' END WHERE id < 3 RETURNING id, code \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
UPDATE keyed SET note = 'id=2' WHERE id = 1 RETURNING code;
UPDATE keyed SET note = 'id=1' WHERE id = 16 RETURNING code;
\c
SET rowbranch.branch = 'main';
UPDATE parts SET note = 'id=2.0' WHERE id = 2 RETURNING id;
UPDATE parts SET note = 'a=5' WHERE id = 3 RETURNING a, id;
UPDATE parts SET note = 'a=1' WHERE id = 3 RETURNING a, id;
SELECT count(*) FROM parts;
\c
SET rowbranch.branch = 'main';
UPDATE parts SET note = 'id=4.0' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE made SET note = 'src=9' WHERE id = 10 RETURNING id;
UPDATE made SET note = 'src=1' WHERE id = 20 RETURNING id;
SELECT string_agg(id::text, ',' ORDER BY id) FROM made;
\c
SET rowbranch.branch = 'main';
UPDATE made SET note = 'src=9' WHERE id = 30;
\c
SET rowbranch.branch = 'main';
UPDATE owner SET note = 'id=10' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE owner SET note = 'id=10' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE owner SET note = 'id=20' WHERE id = 2 RETURNING id;
SELECT id, pid FROM follows;
\c
\set VERBOSITY default
SET rowbranch.branch = 'main';
BEGIN;
UPDATE owner SET note = 'id=40' WHERE id = 4;
SAVEPOINT s;
UPDATE owner SET note = 'id=50' WHERE id = 5;
ROLLBACK TO s;
UPDATE owner SET note = 'id=5' WHERE id = 6;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=2' WHERE id = 3;
\c
\set VERBOSITY default
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=2' WHERE id = 3;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=30' WHERE id = 3 RETURNING id, code, note;
\c
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ',' ORDER BY id) FROM keyed;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=30' WHERE id = 4;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET code = 41 WHERE id = 4;
UPDATE keyed SET note = 'id=40' WHERE id = 4 RETURNING id, code;
SELECT count(*) FROM keyed WHERE id = 4;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=3' WHERE id = 5 RETURNING id;
UPDATE keyed SET note = 'id=4' WHERE id = 40 RETURNING id;
\c
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ',' ORDER BY id) FROM keyed;
\c
SET rowbranch.branch = 'k';
DELETE FROM keyed WHERE id = 6;
UPDATE keyed SET note = 'id=6' WHERE id = 7 RETURNING id, code;
\c
SET rowbranch.branch = 'k';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 8 THEN 'id=80' ELSE 'id=8' END WHERE id IN (8, 9) RETURNING id, code \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'k';
SET enable_indexscan = off;
SET enable_bitmapscan = off;
UPDATE keyed SET note = CASE id WHEN 80 THEN 'id=9' ELSE 'id=80' END WHERE id IN (8, 80) RETURNING id \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=90' WHERE id IN (10, 11);
\c
SET rowbranch.branch = 'k';
INSERT INTO keyed AS t VALUES (10, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=91' RETURNING id, code;
\c
SET rowbranch.branch = 'k';
INSERT INTO keyed AS t VALUES (11, 0, 'x') ON CONFLICT (id) DO UPDATE SET note = 'id=12';
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'code=110' WHERE id = 12;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = 'id=3' WHERE id = 3;
\c
SET rowbranch.branch = 'k';
UPDATE keyed SET note = NULL WHERE id = 3;
UPDATE keyed SET note = 'code=777' WHERE id = 11;
ALTER TABLE keyed ENABLE TRIGGER assign;
\c
SET rowbranch.branch = 'k';
SELECT string_agg(id || ':' || code, ' ' ORDER BY id) FROM keyed;
\c
DELETE FROM said;
SET rowbranch.branch = 'k';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=15' ELSE 'id=1' END WHERE id < 3;
UPDATE keyed SET note = 'id=2' WHERE id = 15;
SELECT what FROM said ORDER BY n;
\c
SET rowbranch.branch = 'k';
SET enable_seqscan = off; SET enable_bitmapscan = off; SET enable_indexscan = on;
UPDATE keyed SET note = CASE id WHEN 1 THEN 'id=16' ELSE 'id=1' END WHERE id < 3 RETURNING id, code \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
UPDATE keyed SET note = 'id=2' WHERE id = 1 RETURNING code;
UPDATE keyed SET note = 'id=1' WHERE id = 16 RETURNING code;
\c
SET rowbranch.branch = 'k';
UPDATE parts SET note = 'id=2.0' WHERE id = 2 RETURNING id;
UPDATE parts SET note = 'a=5' WHERE id = 3 RETURNING a, id;
UPDATE parts SET note = 'a=1' WHERE id = 3 RETURNING a, id;
SELECT count(*) FROM parts;
\c
SET rowbranch.branch = 'k';
UPDATE parts SET note = 'id=4.0' WHERE id = 1;
\c
SET rowbranch.branch = 'k';
UPDATE made SET note = 'src=9' WHERE id = 10 RETURNING id;
UPDATE made SET note = 'src=1' WHERE id = 20 RETURNING id;
SELECT string_agg(id::text, ',' ORDER BY id) FROM made;
\c
SET rowbranch.branch = 'k';
UPDATE made SET note = 'src=9' WHERE id = 30;
\c
SET rowbranch.branch = 'k';
UPDATE owner SET note = 'id=10' WHERE id = 1;
\c
SET rowbranch.branch = 'k';
UPDATE owner SET note = 'id=10' WHERE id = 3;
\c
SET rowbranch.branch = 'k';
UPDATE owner SET note = 'id=20' WHERE id = 2 RETURNING id;
SELECT id, pid FROM follows;
\c
\set VERBOSITY default
SET rowbranch.branch = 'k';
BEGIN;
UPDATE owner SET note = 'id=40' WHERE id = 4;
SAVEPOINT s;
UPDATE owner SET note = 'id=50' WHERE id = 5;
ROLLBACK TO s;
UPDATE owner SET note = 'id=5' WHERE id = 6;
\set VERBOSITY sqlstate
\c
SET rowbranch.branch = 'k';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'other';
SELECT string_agg(id::text, ',' ORDER BY id) FROM keyed;
\c
SET rowbranch.branch = 'other';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'other';
UPDATE keyed SET note = 'code=31' WHERE id = 3 RETURNING id, code;
SELECT id FROM keyed WHERE id = 3 FOR UPDATE;
\c
SET rowbranch.branch = 'main';
SELECT rowbranch.merge('other');
\c
SELECT pk, parent_row IS NULL OR (parent_row->>'code')::int = 50 FROM rowbranch.conflicts('other');
\c
SELECT rowbranch.create_branch('p');
SET rowbranch.branch = 'p';
UPDATE owner SET note = 'id=60' WHERE id = 6;
SELECT rowbranch.create_branch('c', 'p');
UPDATE owner SET note = 'id=6' WHERE id = 5;
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'c';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'c';
UPDATE owner SET note = 'id=6' WHERE id = 4 RETURNING id;
\c
SET rowbranch.branch = 'c';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SET rowbranch.branch = 'p';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SELECT pk->>'id', op FROM rowbranch.diff('p') WHERE tbl = 'owner'::regclass ORDER BY (pk->>'id')::int;
\c
SELECT rowbranch.merge('c') > 0;
SELECT rowbranch.merge('p') > 0;
\c
SET rowbranch.branch = 'main';
SELECT string_agg(id::text, ',' ORDER BY id) FROM owner;
\c
SELECT rowbranch.create_branch('r');
\c :"testdb" :"boot"
DROP DATABASE IF EXISTS rb_trigger_assigned_unique;
CREATE DATABASE rb_trigger_assigned_unique;
\c rb_trigger_assigned_unique :"boot"
CREATE EXTENSION pg_rowbranch;
CREATE FUNCTION assign() RETURNS trigger LANGUAGE plpgsql AS $$ DECLARE m text[] := regexp_match(NEW.note, '^(\w+)=(.*)$'); BEGIN IF m IS NOT NULL THEN NEW := jsonb_populate_record(NEW, jsonb_build_object(m[1], m[2])); END IF; RETURN NEW; END $$;
CREATE TABLE coded (id int PRIMARY KEY, code int UNIQUE, note text);
INSERT INTO coded SELECT k, k * 10 FROM generate_series(1, 6) k;
CREATE TABLE paired (id int PRIMARY KEY, code int, note text, UNIQUE (id, code));
INSERT INTO paired SELECT * FROM coded;
CREATE TRIGGER assign BEFORE UPDATE ON coded FOR EACH ROW EXECUTE FUNCTION assign();
CREATE TRIGGER assign BEFORE UPDATE ON paired FOR EACH ROW EXECUTE FUNCTION assign();
CREATE TABLE coded_kids (id int PRIMARY KEY, pcode int REFERENCES coded (code));
INSERT INTO coded_kids VALUES (1, 10);
CREATE TABLE coded_plain (id int PRIMARY KEY, pcode int REFERENCES coded (code));
INSERT INTO coded_plain VALUES (1, 20);
CREATE TABLE coded_pairs (id int PRIMARY KEY, pid int, pcode int, FOREIGN KEY (pid, pcode) REFERENCES paired (id, code));
INSERT INTO coded_pairs VALUES (1, 3, 30);
CREATE TABLE coded_follows (id int PRIMARY KEY, pcode int REFERENCES coded (code) ON UPDATE CASCADE);
INSERT INTO coded_follows VALUES (1, 40);
SELECT rowbranch.enable(t) FROM unnest(ARRAY['coded', 'paired', 'coded_kids', 'coded_pairs', 'coded_follows']::regclass[]) t \g (format=unaligned footer=off) | (IFS= read -r h; printf '%s\n' "$h"; LC_ALL=C sort)
SELECT rowbranch.create_branch('u');
\c
SET rowbranch.branch = 'main';
UPDATE coded SET note = 'code=510' WHERE id = 1;
\c
SET rowbranch.branch = 'main';
UPDATE coded SET note = 'code=520' WHERE id = 2;
\c
SET rowbranch.branch = 'main';
UPDATE paired SET note = 'code=530' WHERE id = 3;
\c
SET rowbranch.branch = 'main';
UPDATE coded SET note = 'code=540' WHERE id = 4 RETURNING code;
SELECT pcode FROM coded_follows;
\c
SET rowbranch.branch = 'main';
UPDATE coded SET note = 'code=560' WHERE id = 6 RETURNING code;
UPDATE coded SET note = 'x' WHERE id = 1 RETURNING code;
\c
SET rowbranch.branch = 'main';
UPDATE coded SET note = 'code=510' WHERE id = 1;
\c
SET rowbranch.branch = 'u';
UPDATE coded SET note = 'code=510' WHERE id = 1;
\c
SET rowbranch.branch = 'u';
UPDATE coded SET note = 'code=520' WHERE id = 2;
\c
SET rowbranch.branch = 'u';
UPDATE paired SET note = 'code=530' WHERE id = 3;
\c
SET rowbranch.branch = 'u';
UPDATE coded SET note = 'code=540' WHERE id = 4 RETURNING code;
SELECT pcode FROM coded_follows;
\c
SET rowbranch.branch = 'u';
UPDATE coded SET note = 'code=560' WHERE id = 6 RETURNING code;
UPDATE coded SET note = 'x' WHERE id = 1 RETURNING code;
\c
SET rowbranch.branch = 'u';
UPDATE coded SET note = 'code=510' WHERE id = 1;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_trigger_assigned;
DROP DATABASE rb_trigger_assigned_key;
DROP DATABASE rb_trigger_assigned_unique;
