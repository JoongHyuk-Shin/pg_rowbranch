\set VERBOSITY terse
CREATE SCHEMA keys;
SET search_path = keys;
CREATE TABLE parent (gone integer, id integer PRIMARY KEY, code integer UNIQUE, name text);
ALTER TABLE parent DROP COLUMN gone;
CREATE TABLE c_na (id integer PRIMARY KEY, pid integer REFERENCES parent, note text);
CREATE TABLE c_dc (id integer PRIMARY KEY, pid integer REFERENCES parent ON DELETE CASCADE);
CREATE TABLE c_dc_of_dc (id integer PRIMARY KEY, up integer REFERENCES c_dc ON DELETE CASCADE);
CREATE TABLE c_code (id integer PRIMARY KEY, code integer REFERENCES parent (code) ON DELETE CASCADE);
CREATE TABLE c_rs (id integer PRIMARY KEY, pid integer REFERENCES parent ON DELETE RESTRICT);
CREATE TABLE c_sn (id integer PRIMARY KEY, pid integer REFERENCES parent ON DELETE SET NULL);
CREATE TABLE c_sd (id integer PRIMARY KEY, pid integer DEFAULT 15 REFERENCES parent ON DELETE SET DEFAULT);
CREATE TABLE pair (a integer, b bigint, PRIMARY KEY (a, b));
CREATE TABLE pair_child (id integer PRIMARY KEY, a integer, b integer, FOREIGN KEY (a, b) REFERENCES pair MATCH FULL);
CREATE TABLE self (id integer PRIMARY KEY, up integer REFERENCES self);
CREATE TABLE late (id integer PRIMARY KEY, pid integer REFERENCES parent DEFERRABLE INITIALLY DEFERRED);
CREATE TABLE soon (id integer PRIMARY KEY, pid integer REFERENCES parent DEFERRABLE);
INSERT INTO parent SELECT n, 100 + n, 'p' || n FROM generate_series(1, 20) n;
INSERT INTO c_na VALUES (1, 1);
INSERT INTO c_dc VALUES (1, 2), (2, 4);
INSERT INTO c_dc_of_dc VALUES (1, 2);
INSERT INTO c_code VALUES (1, 103);
INSERT INTO c_rs VALUES (1, 12);
INSERT INTO c_sn VALUES (1, 13);
INSERT INTO c_sd VALUES (1, 14);
INSERT INTO pair VALUES (1, 1), (2, 2);
INSERT INTO self VALUES (1, NULL), (2, 1), (3, 2);
INSERT INTO late VALUES (1, 17), (2, 19);
SELECT count(rowbranch.enable(oid)) FROM pg_class WHERE relnamespace = 'keys'::regnamespace AND relkind = 'r';
SELECT rowbranch.create_branch('keys'), rowbranch.create_branch('keys_beside');
CREATE FUNCTION left_of_the_rows() RETURNS TABLE (tbl text, keys integer[]) LANGUAGE sql AS $$
  SELECT 'parent', array_agg(id ORDER BY id) FROM parent UNION ALL SELECT 'c_na', array_agg(pid ORDER BY id) FROM c_na
  UNION ALL SELECT 'c_dc', array_agg(pid ORDER BY id) FROM c_dc UNION ALL SELECT 'c_dc_of_dc', array_agg(up ORDER BY id) FROM c_dc_of_dc
  UNION ALL SELECT 'c_code', array_agg(code ORDER BY id) FROM c_code UNION ALL SELECT 'c_sn', array_agg(pid ORDER BY id) FROM c_sn
  UNION ALL SELECT 'c_sd', array_agg(pid ORDER BY id) FROM c_sd UNION ALL SELECT 'pair_child', array_agg(a ORDER BY id) FROM pair_child
  UNION ALL SELECT 'self', array_agg(id ORDER BY id) FROM self UNION ALL SELECT 'late', array_agg(pid ORDER BY id) FROM late
  UNION ALL SELECT 'soon', array_agg(pid ORDER BY id) FROM soon
$$;

SET rowbranch.branch = 'keys';
INSERT INTO c_na VALUES (2, 99);
INSERT INTO c_na VALUES (2, 5), (3, NULL);
UPDATE c_na SET note = 'x' WHERE id = 1;
UPDATE c_na SET pid = 98 WHERE id = 1;
INSERT INTO c_na VALUES (2, 98) ON CONFLICT (id) DO UPDATE SET pid = excluded.pid;
COPY c_na (id, pid) FROM stdin;
4	97
\.
WITH unread AS (INSERT INTO c_na VALUES (4, 97)) SELECT 1;
WITH made AS (INSERT INTO parent VALUES (21, 121)) INSERT INTO c_na VALUES (4, 21);
\set VERBOSITY default
INSERT INTO c_na VALUES (5, 99);
DELETE FROM parent WHERE id = 5;
\set VERBOSITY terse
UPDATE parent SET name = 'renamed' WHERE id = 5;
DELETE FROM parent WHERE id = 4;
DELETE FROM parent WHERE id IN (13, 14);
DELETE FROM parent WHERE id = 12;
DELETE FROM self WHERE id = 2;
BEGIN; DELETE FROM self; ROLLBACK;
INSERT INTO self VALUES (10, 11), (11, 10);
UPDATE parent SET id = 60 WHERE id = 6;
UPDATE parent SET id = 100 WHERE id = 1;
UPDATE parent SET id = 200 WHERE id = 2;
UPDATE parent SET id = 30 WHERE id = 3;
WITH gone AS (DELETE FROM parent WHERE id = 8 RETURNING id) UPDATE parent SET id = 90 WHERE id = 9 AND (SELECT count(*) FROM gone) = 1;
WITH moved AS (UPDATE parent SET id = 116 WHERE id = 1 RETURNING id) UPDATE c_na SET pid = 116 WHERE pid = 1 AND (SELECT count(*) FROM moved) = 1;
UPDATE c_na SET id = 9, pid = 99 WHERE id = 3;
INSERT INTO pair_child VALUES (1, 1, 1), (2, NULL, NULL);
INSERT INTO pair_child VALUES (3, 1, NULL);
INSERT INTO pair_child VALUES (4, 1, 2);
UPDATE pair_child SET a = 2, b = 2 WHERE id = 1;
DELETE FROM pair WHERE a = 2;
DELETE FROM pair WHERE a = 1;

BEGIN; INSERT INTO late VALUES (10, 30); INSERT INTO late VALUES (11, 51); INSERT INTO parent VALUES (51); COMMIT;
BEGIN; INSERT INTO late VALUES (12, 52); SELECT 'still here' AS before_commit; COMMIT;
BEGIN; SET CONSTRAINTS late_pid_fkey IMMEDIATE; INSERT INTO late VALUES (12, 52); COMMIT;
BEGIN; INSERT INTO late VALUES (13, 52); UPDATE late SET pid = 51 WHERE id = 13; INSERT INTO late VALUES (14, 52); DELETE FROM late WHERE id = 14; COMMIT;
INSERT INTO soon VALUES (1, 52);
BEGIN; SET CONSTRAINTS ALL DEFERRED; INSERT INTO soon VALUES (1, 53); INSERT INTO parent VALUES (53); COMMIT;
BEGIN; DELETE FROM parent WHERE id = 17; DELETE FROM late WHERE pid = 17; COMMIT;
BEGIN; UPDATE parent SET id = 190 WHERE id = 19; SELECT 'still here' AS before_commit; COMMIT;
BEGIN; INSERT INTO late VALUES (15, 53); SET rowbranch.branch = 'keys_beside'; COMMIT;
SET rowbranch.branch = 'keys';
BEGIN; INSERT INTO late VALUES (16, 8); SET rowbranch.branch = 'keys_beside'; COMMIT;
SELECT * FROM left_of_the_rows() ORDER BY tbl;
SET rowbranch.branch = 'keys_beside';
DELETE FROM parent WHERE id = 4;
INSERT INTO c_na VALUES (2, 53);
SELECT * FROM left_of_the_rows() ORDER BY tbl;
RESET rowbranch.branch;
SELECT * FROM left_of_the_rows() ORDER BY tbl;

CREATE TABLE up_parent (id integer PRIMARY KEY);
CREATE TABLE up_child (id integer PRIMARY KEY, pid integer REFERENCES up_parent ON UPDATE CASCADE);
CREATE TABLE plain_child (id integer PRIMARY KEY, pid integer REFERENCES up_parent ON UPDATE CASCADE ON DELETE CASCADE);
CREATE TABLE plain_parent (id integer PRIMARY KEY);
CREATE TABLE to_plain (id integer PRIMARY KEY, pid integer REFERENCES plain_parent);
INSERT INTO up_parent VALUES (1), (2), (3);
INSERT INTO plain_child VALUES (1, 1);
INSERT INTO plain_parent VALUES (1);
SELECT rowbranch.enable('up_parent'), rowbranch.enable('to_plain');
SET rowbranch.branch = 'keys';
UPDATE up_parent SET id = 10 WHERE id = 1;
DELETE FROM up_parent WHERE id = 1;
UPDATE up_parent SET id = 20 WHERE id = 2;
INSERT INTO to_plain VALUES (1, 1);
INSERT INTO to_plain VALUES (2, 2);
RESET rowbranch.branch;
SELECT rowbranch.enable('up_child');
SET rowbranch.branch = 'keys';
UPDATE up_parent SET id = 30 WHERE id = 3;
TRUNCATE up_parent;
BEGIN; TRUNCATE self; SELECT count(*) FROM self; ROLLBACK;
RESET rowbranch.branch;
SELECT * FROM plain_child;

ALTER TABLE up_child DISABLE TRIGGER ALL;
SET rowbranch.branch = 'keys';
INSERT INTO up_child VALUES (1, 77);
RESET rowbranch.branch;
ALTER TABLE up_child ENABLE TRIGGER ALL;

CREATE ROLE regress_key_writer;
GRANT USAGE ON SCHEMA keys TO regress_key_writer;
GRANT SELECT, INSERT, UPDATE, DELETE ON c_na TO regress_key_writer;
SET rowbranch.branch = 'keys';
SET ROLE regress_key_writer;
INSERT INTO c_na VALUES (6, 7);
RESET ROLE;
RESET rowbranch.branch;
REVOKE SELECT ON c_na FROM regress_key_writer;
SET rowbranch.branch = 'keys';
SET ROLE regress_key_writer;
\set VERBOSITY default
INSERT INTO c_na VALUES (7, 99);
\set VERBOSITY terse
RESET ROLE;
RESET rowbranch.branch;

CREATE TABLE top (id integer PRIMARY KEY);
CREATE TABLE mid (id integer PRIMARY KEY, top integer REFERENCES top ON DELETE CASCADE);
CREATE TABLE leaf (id integer PRIMARY KEY, mid integer REFERENCES mid);
INSERT INTO top VALUES (1), (2), (3);
INSERT INTO mid VALUES (1, 1), (2, 2), (3, 3);
INSERT INTO leaf VALUES (1, 1), (2, 2), (3, 3);
SELECT rowbranch.enable('mid'), rowbranch.enable('leaf');
SET plan_cache_mode = force_generic_plan;
SET rowbranch.branch = 'keys';
DELETE FROM leaf;
DELETE FROM top WHERE id = 3;
DELETE FROM mid WHERE id = 2;
DELETE FROM top WHERE id = 1;
RESET rowbranch.branch;
RESET plan_cache_mode;
SELECT (SELECT array_agg(id ORDER BY id) FROM top) AS top, (SELECT array_agg(id ORDER BY id) FROM mid) AS mid;

CREATE TABLE added_parent (id integer PRIMARY KEY);
CREATE TABLE added_child (id integer PRIMARY KEY, pid integer);
INSERT INTO added_parent VALUES (1), (2);
INSERT INTO added_child VALUES (1, 1);
SELECT rowbranch.enable('added_parent'), rowbranch.enable('added_child');
CREATE VIEW key_triggers AS SELECT count(*) AS made, count(*) FILTER (WHERE tgdeferrable) AS deferrable, count(*) FILTER (WHERE tginitdeferred) AS deferred
  FROM pg_trigger t JOIN rowbranch.enabled e ON t.tgrelid = e.layer WHERE e.relid IN ('added_parent'::regclass, 'added_child'::regclass) AND t.tgname ~ '^rb_relay_(rows|moved_keys)';
SET rowbranch.branch = 'keys';
INSERT INTO added_child VALUES (2, 9);
RESET rowbranch.branch;
\set VERBOSITY default
\set SHOW_CONTEXT never
ALTER TABLE added_child ADD CONSTRAINT added FOREIGN KEY (pid) REFERENCES added_parent;
\set VERBOSITY terse
ALTER TABLE added_child ADD CONSTRAINT added FOREIGN KEY (pid) REFERENCES added_parent NOT VALID;
SET rowbranch.branch = 'keys';
INSERT INTO added_child VALUES (3, 9);
RESET rowbranch.branch;
ALTER TABLE added_child VALIDATE CONSTRAINT added;
SET rowbranch.branch = 'keys';
DELETE FROM added_child WHERE id = 2;
RESET rowbranch.branch;
BEGIN ISOLATION LEVEL REPEATABLE READ; ALTER TABLE added_child VALIDATE CONSTRAINT added; ROLLBACK;
ALTER TABLE added_child VALIDATE CONSTRAINT added;
TABLE key_triggers;
ALTER TABLE added_child ALTER CONSTRAINT added DEFERRABLE INITIALLY DEFERRED;
TABLE key_triggers;
CREATE FUNCTION keep_row() RETURNS trigger LANGUAGE plpgsql AS 'BEGIN RETURN NEW; END';
CREATE TRIGGER kept BEFORE INSERT ON added_child FOR EACH ROW EXECUTE FUNCTION keep_row();
SET rowbranch.branch = 'keys';
BEGIN;
INSERT INTO added_child VALUES (5, 99);
ALTER TABLE added_child ALTER CONSTRAINT added DEFERRABLE INITIALLY IMMEDIATE;
COMMIT;
BEGIN;
ALTER TABLE added_child ALTER CONSTRAINT added DEFERRABLE INITIALLY IMMEDIATE;
INSERT INTO added_child VALUES (5, 99);
ROLLBACK;
BEGIN;
INSERT INTO added_child VALUES (5, 99);
DROP TRIGGER kept ON added_child;
ALTER TABLE added_child ALTER CONSTRAINT added NOT DEFERRABLE;
ROLLBACK;
BEGIN;
INSERT INTO added_child VALUES (5, 99);
SELECT count(rowbranch.defer_layer_trigger(e.layer, t.oid, false))
  FROM rowbranch.enabled e JOIN pg_trigger t ON t.tgrelid = e.layer WHERE e.relid = 'added_child'::regclass AND t.tginitdeferred;
INSERT INTO added_child VALUES (6, 99);
ROLLBACK;
RESET rowbranch.branch;
DROP FUNCTION keep_row() CASCADE;
ALTER TABLE added_child DROP CONSTRAINT added;
TABLE key_triggers;

CREATE TABLE taken_parent (a integer, b integer, note text, PRIMARY KEY (a, b));
CREATE TABLE taken_child (id integer PRIMARY KEY, a integer, b integer, note text, FOREIGN KEY (a, b) REFERENCES taken_parent);
INSERT INTO taken_parent SELECT a, b FROM generate_series(1, 5) a, generate_series(1, 2) b WHERE (a, b) <> (2, 2);
INSERT INTO taken_child VALUES (1, 1, 1), (2, 1, 1), (3, 1, 1);
SELECT rowbranch.enable('taken_parent'), rowbranch.enable('taken_child');
SELECT count(rowbranch.create_branch('taking_' || n)) FROM generate_series(1, 4) n;
SET rowbranch.branch = 'taking_1';
INSERT INTO taken_child VALUES (10, 4, 1);
SET rowbranch.branch = 'taking_2';
DELETE FROM taken_parent WHERE (a, b) = (5, 1);
SET rowbranch.branch = 'taking_3';
UPDATE taken_child SET a = 2 WHERE id = 1;
SET rowbranch.branch = 'taking_4';
UPDATE taken_child SET note = 'of the branch' WHERE id = 2;
RESET rowbranch.branch;
UPDATE taken_child SET note = 'of main' WHERE id = 3;
SET rowbranch.branch = 'taking_3';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
UPDATE taken_child SET b = 2 WHERE id = 1;
SET rowbranch.branch = 'taking_3';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
DELETE FROM taken_parent WHERE (a, b) = (4, 1);
INSERT INTO taken_parent VALUES (6, 1);
INSERT INTO taken_child VALUES (11, 5, 1);
UPDATE taken_child SET a = 6 WHERE id = 2;
\set VERBOSITY default
\set SHOW_CONTEXT never
SET rowbranch.branch = 'taking_1';
SELECT rowbranch.merge_from('main');
SET rowbranch.branch = 'taking_2';
SELECT rowbranch.merge_from('main');
\set VERBOSITY terse
SET rowbranch.branch = 'taking_4';
SELECT rowbranch.merge_from('main');
SELECT * FROM taken_child WHERE id = 2;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('under_taking_4', 'taking_4');
SET rowbranch.branch = 'under_taking_4';
INSERT INTO taken_child VALUES (12, 3, 1);
SET rowbranch.branch = 'taking_4';
DELETE FROM taken_parent WHERE (a, b) = (3, 1);
RESET rowbranch.branch;
SELECT rowbranch.merge('under_taking_4');
SET rowbranch.branch = 'taking_4';
INSERT INTO taken_parent VALUES (3, 1);
RESET rowbranch.branch;
SELECT rowbranch.merge('under_taking_4');

SELECT rowbranch.create_branch('deciding');
SET rowbranch.branch = 'deciding';
UPDATE taken_child SET a = 3 WHERE id = 3;
RESET rowbranch.branch;
INSERT INTO taken_parent VALUES (7, 1);
UPDATE taken_child SET a = 7 WHERE id = 3;
SET rowbranch.branch = 'deciding';
SELECT rowbranch.resolve('main', 'taken_child', '{"id": 3}', 'theirs');
INSERT INTO taken_parent VALUES (7, 1);
SELECT rowbranch.resolve('main', 'taken_child', '{"id": 3}', 'theirs');
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;

CREATE TABLE read_parent (id integer PRIMARY KEY);
CREATE TABLE read_child (id integer PRIMARY KEY, pid integer REFERENCES read_parent ON DELETE CASCADE);
CREATE TABLE reader (id integer PRIMARY KEY, n integer);
CREATE TABLE read_late (id integer PRIMARY KEY, pid integer REFERENCES read_parent DEFERRABLE INITIALLY DEFERRED, note text);
INSERT INTO read_parent SELECT generate_series(1, 9);
INSERT INTO read_child SELECT n, n FROM generate_series(1, 5) n;
INSERT INTO reader SELECT n, 0 FROM generate_series(1, 9) n;
SELECT rowbranch.enable('read_parent'), rowbranch.enable('read_child'), rowbranch.enable('reader'), rowbranch.enable('read_late');
SELECT rowbranch.create_branch('reading');
SET rowbranch.branch = 'reading';
WITH gone AS (DELETE FROM read_parent WHERE id = 1 RETURNING id) UPDATE reader SET n = 1 FROM gone WHERE reader.id = gone.id;
WITH gone AS (DELETE FROM read_parent WHERE id = 2 RETURNING id) UPDATE reader SET id = (SELECT id + 10 FROM gone) WHERE id = 2;
WITH moved AS (UPDATE read_parent SET id = 13 WHERE id = 3 RETURNING id) UPDATE reader SET n = 1 FROM moved WHERE reader.id = moved.id - 10;
WITH moved AS (UPDATE read_parent SET id = 19 WHERE id = 9 RETURNING id) UPDATE reader SET n = 1 FROM moved WHERE reader.id = moved.id - 10;
WITH added AS (INSERT INTO read_child VALUES (6, 99) RETURNING id) UPDATE reader SET n = 1 FROM added WHERE reader.id = added.id;
SELECT array_agg(id ORDER BY id) AS children, (SELECT array_agg(id ORDER BY id) FROM read_parent) AS parents FROM read_child;
WITH switched AS (INSERT INTO read_child VALUES (7, 9) RETURNING set_config('rowbranch.branch', 'main', false)) SELECT * FROM switched;
SET rowbranch.branch = 'reading';
BEGIN;
INSERT INTO read_late VALUES (1, 99);
UPDATE read_late SET note = 'written again' WHERE id = 1;
COMMIT;
RESET rowbranch.branch;
SELECT rowbranch.create_branch('under_reading', 'reading');
SET rowbranch.branch = 'reading';
BEGIN;
INSERT INTO read_late VALUES (1, 99);
SELECT rowbranch.merge_from('main');
ROLLBACK;
BEGIN;
INSERT INTO read_late VALUES (1, 4);
SELECT rowbranch.create_branch('beside_reading', 'reading');
INSERT INTO read_late VALUES (2, 99);
SELECT rowbranch.create_branch('never_made', 'reading');
ROLLBACK;
RESET rowbranch.branch;

CREATE TABLE visited_parent (id integer PRIMARY KEY);
CREATE TABLE visited_child (id integer REFERENCES visited_parent);
CREATE TABLE follower (id integer PRIMARY KEY, pid integer REFERENCES visited_parent ON DELETE CASCADE);
INSERT INTO visited_parent VALUES (1), (2);
INSERT INTO follower VALUES (1, 1), (2, 2);
SET keys.parent = 5;
CREATE FUNCTION parent_from_a_function() RETURNS integer LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM visited_parent WHERE id = 1;
    INSERT INTO visited_child VALUES (2);
    IF current_setting('keys.parent') = '5' THEN
        UPDATE reader SET n = 5 WHERE id = 5;
    END IF;
    RETURN current_setting('keys.parent');
END
$$;
CREATE TABLE middle (id integer PRIMARY KEY, root integer REFERENCES visited_parent ON DELETE CASCADE);
CREATE TABLE defaulted (id integer PRIMARY KEY, pid integer DEFAULT parent_from_a_function() REFERENCES middle ON DELETE SET DEFAULT DEFERRABLE INITIALLY DEFERRED);
INSERT INTO visited_parent VALUES (3);
INSERT INTO middle VALUES (5, NULL), (6, NULL), (7, 3);
INSERT INTO defaulted VALUES (1, 6), (2, 7);
SELECT rowbranch.enable('follower'), rowbranch.enable('middle'), rowbranch.enable('defaulted');
SELECT rowbranch.create_branch('defaulting');
SET rowbranch.branch = 'defaulting';
UPDATE defaulted SET pid = 5 WHERE id = 2;
SET plan_cache_mode = force_generic_plan;
BEGIN;
DELETE FROM middle WHERE id = 6;
SELECT (SELECT array_agg(pid ORDER BY id) FROM defaulted) AS defaulted, (SELECT n FROM reader WHERE id = 5) AS reader, (SELECT array_agg(id ORDER BY id) FROM follower) AS follower;
SET keys.parent = 7;
SAVEPOINT before_the_table;
DELETE FROM visited_parent WHERE id = 3;
ROLLBACK TO before_the_table;
COMMIT;
RESET plan_cache_mode;
RESET rowbranch.branch;
SELECT (SELECT array_agg(pid ORDER BY id) FROM defaulted) AS defaulted, (SELECT n FROM reader WHERE id = 5) AS reader, (SELECT array_agg(id ORDER BY id) FROM follower) AS follower;

CREATE ROLE regress_key_parent_owner;
CREATE ROLE regress_key_child_owner;
GRANT USAGE ON SCHEMA keys TO regress_key_parent_owner, regress_key_child_owner;
CREATE TABLE owned_parent (id integer PRIMARY KEY, note text);
CREATE TABLE owned_child (id integer PRIMARY KEY, pid integer);
INSERT INTO owned_parent VALUES (1), (2);
INSERT INTO owned_child VALUES (1, 1);
SELECT rowbranch.enable('owned_parent'), rowbranch.enable('owned_child');
ALTER TABLE owned_parent OWNER TO regress_key_parent_owner;
ALTER TABLE owned_child OWNER TO regress_key_child_owner;
ALTER TABLE owned_parent ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
ALTER TABLE owned_child ENABLE ROW LEVEL SECURITY, FORCE ROW LEVEL SECURITY;
SELECT rowbranch.create_branch('owned');
SET rowbranch.branch = 'owned';
INSERT INTO owned_child VALUES (2, 9);
RESET rowbranch.branch;
ALTER TABLE owned_child ADD FOREIGN KEY (pid) REFERENCES owned_parent;
SET rowbranch.branch = 'owned';
UPDATE owned_child SET pid = 2 WHERE id = 2;
RESET rowbranch.branch;
ALTER TABLE owned_child ADD FOREIGN KEY (pid) REFERENCES owned_parent;
UPDATE owned_parent SET note = 'of main' WHERE id = 1;
SET rowbranch.branch = 'owned';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;
GRANT SELECT ON owned_parent TO regress_key_child_owner;
DELETE FROM owned_parent WHERE id = 2;
SET rowbranch.branch = 'owned';
SELECT rowbranch.merge_from('main');
RESET rowbranch.branch;

CREATE TABLE left_parent (id integer PRIMARY KEY);
CREATE TABLE left_child (id integer PRIMARY KEY, pid integer REFERENCES left_parent DEFERRABLE INITIALLY DEFERRED);
SELECT rowbranch.enable('left_parent'), rowbranch.enable('left_child');
SELECT rowbranch.create_branch('leaving');
SELECT rowbranch.create_branch('under_leaving', 'leaving');
SET rowbranch.branch = 'leaving';
BEGIN;
INSERT INTO left_parent VALUES (1);
INSERT INTO left_child VALUES (1, 1);
SELECT rowbranch.merge_from('main');
DELETE FROM left_child;
DELETE FROM left_parent;
COMMIT;
RESET rowbranch.branch;
SELECT rowbranch.drop_branch('under_leaving'), rowbranch.drop_branch('leaving');

BEGIN;
SET LOCAL rowbranch.branch = 'defaulting';
DELETE FROM read_parent WHERE id = 7;
SET LOCAL rowbranch.branch = 'main';
SELECT rowbranch.drop_branch('defaulting');
COMMIT;
SELECT count(rowbranch.drop_branch(name)) FROM (VALUES ('under_reading'), ('reading'), ('owned')) AS made(name);
SELECT rowbranch.drop_branch('under_taking_4');
SELECT count(rowbranch.drop_branch(name)) FROM rowbranch.branches() WHERE name LIKE 'keys%' OR name LIKE 'taking%' OR name = 'deciding';
DROP OWNED BY regress_key_writer;
DROP ROLE regress_key_writer;
SELECT count(rowbranch.disable(relid)) FROM rowbranch.enabled WHERE relid::regclass::text !~ '\.' AND relid IN (SELECT oid FROM pg_class WHERE relnamespace = 'keys'::regnamespace);
RESET search_path;
SET client_min_messages = warning;
DROP SCHEMA keys CASCADE;
DROP ROLE regress_key_parent_owner, regress_key_child_owner;
RESET client_min_messages;
\set VERBOSITY default
