\set VERBOSITY sqlstate
SELECT current_database() AS testdb, current_user AS boot \gset
\c
DROP DATABASE IF EXISTS rb_replica_role;
CREATE DATABASE rb_replica_role;
\c rb_replica_role :"boot"
SET client_min_messages = warning;
\o /dev/null
CREATE EXTENSION pg_rowbranch;
CREATE TABLE seen (n serial, what text);
CREATE FUNCTION note() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN
      INSERT INTO seen (what) VALUES (concat_ws(' ', TG_NAME, TG_OP, CASE WHEN TG_LEVEL = 'ROW' THEN coalesce(NEW.id, OLD.id) END));
      RETURN NULL; END $$;
CREATE FUNCTION mark() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN NEW.note := NEW.note || '+r'; RETURN NEW; END $$;
CREATE TABLE shop (id int PRIMARY KEY, code int CHECK (code > 0), tag text UNIQUE, note text NOT NULL,
  span int4range, EXCLUDE USING gist (span WITH &&)) \;
INSERT INTO shop SELECT k, k, 't' || k, 'n', int4range(k * 10, k * 10 + 5) FROM generate_series(1, 8) k \;
CREATE TABLE kids (id int PRIMARY KEY, pid int REFERENCES shop ON DELETE CASCADE) \;
INSERT INTO kids SELECT k, k FROM generate_series(1, 8) k \;
CREATE TABLE pk (id int PRIMARY KEY, pid int REFERENCES shop) \;
INSERT INTO pk VALUES (1, 6), (2, 8) \;
CREATE TRIGGER a_origin AFTER INSERT OR UPDATE OR DELETE ON shop FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TRIGGER b_replica BEFORE INSERT OR UPDATE ON shop FOR EACH ROW EXECUTE FUNCTION mark() \;
CREATE TRIGGER c_always AFTER INSERT ON shop FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER d_kids AFTER INSERT OR DELETE ON kids FOR EACH ROW EXECUTE FUNCTION note() \;
ALTER TABLE shop ENABLE REPLICA TRIGGER b_replica \;
ALTER TABLE shop ENABLE ALWAYS TRIGGER c_always;
CREATE TABLE shop_p (id int PRIMARY KEY, code int CHECK (code > 0), tag text UNIQUE, note text NOT NULL,
  span int4range, EXCLUDE USING gist (span WITH &&)) \;
INSERT INTO shop_p SELECT k, k, 't' || k, 'n', int4range(k * 10, k * 10 + 5) FROM generate_series(1, 8) k \;
CREATE TABLE kids_p (id int PRIMARY KEY, pid int REFERENCES shop_p ON DELETE CASCADE) \;
INSERT INTO kids_p SELECT k, k FROM generate_series(1, 8) k \;
CREATE TABLE pk_p (id int PRIMARY KEY, pid int REFERENCES shop_p) \;
INSERT INTO pk_p VALUES (1, 6), (2, 8) \;
CREATE TRIGGER a_origin AFTER INSERT OR UPDATE OR DELETE ON shop_p FOR EACH ROW EXECUTE FUNCTION note() \;
CREATE TRIGGER b_replica BEFORE INSERT OR UPDATE ON shop_p FOR EACH ROW EXECUTE FUNCTION mark() \;
CREATE TRIGGER c_always AFTER INSERT ON shop_p FOR EACH STATEMENT EXECUTE FUNCTION note() \;
CREATE TRIGGER d_kids AFTER INSERT OR DELETE ON kids_p FOR EACH ROW EXECUTE FUNCTION note() \;
ALTER TABLE shop_p ENABLE REPLICA TRIGGER b_replica \;
ALTER TABLE shop_p ENABLE ALWAYS TRIGGER c_always;
SELECT rowbranch.enable(t) FROM unnest(ARRAY['shop', 'kids']::regclass[]) t;
SELECT rowbranch.create_branch('f');
\o
\c
SELECT string_agg(user_rel::text, ',' ORDER BY user_rel::text) FROM rowbranch.enabled;
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (10, 1, 't10', 'n', '[100,101)') RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{10}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{10}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (10, 1, 't10', 'n', '[100,101)') RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{10}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{10}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
INSERT INTO shop VALUES (11, 1, 't11', 'n', '[110,111)') RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{11}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{11}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (11, 1, 't11', 'n', '[110,111)') RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{11}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{11}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (12, 1, 't1', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1,12}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (12, 1, 't1', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
INSERT INTO shop VALUES (12, 1, 't2', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{2,12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{2,12}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (12, 1, 't2', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{2,12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{2,12}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (12, 0, 't12', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{12}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (12, 0, 't12', 'n', '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (12, 1, 't12', NULL, '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{12}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (12, 1, 't12', NULL, '[120,121)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{12}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (12, 1, 't12', 'n', '[12,13)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1,12}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (12, 1, 't12', 'n', '[12,13)');
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1,12}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
UPDATE shop SET tag = 't3' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1,3}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1,3}');
\c
SET session_replication_role = replica;
UPDATE shop_p SET tag = 't3' WHERE id = 1;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1,3}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1,3}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
UPDATE shop SET id = 70 WHERE id = 2 RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{2,70}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{2,70}');
\c
SET session_replication_role = replica;
UPDATE shop_p SET id = 70 WHERE id = 2 RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{2,70}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{2,70}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
UPDATE shop SET id = 71 WHERE id = 3 RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{3,71}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{3,71}');
\c
SET session_replication_role = replica;
UPDATE shop_p SET id = 71 WHERE id = 3 RETURNING id, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{3,71}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{3,71}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
COPY shop (id, code, tag, note, span) FROM STDIN;
20	2	t20	n	[200,201)
21	2	t21	n	[210,211)
\.
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{20,21}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{20,21}');
\c
SET session_replication_role = replica;
COPY shop_p (id, code, tag, note, span) FROM STDIN;
20	2	t20	n	[200,201)
21	2	t21	n	[210,211)
\.
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{20,21}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{20,21}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
COPY shop (id, code, tag, note, span) FROM STDIN;
22	2	t4	n	[220,221)
\.
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{4,22}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{4,22}');
\c
SET session_replication_role = replica;
COPY shop_p (id, code, tag, note, span) FROM STDIN;
22	2	t4	n	[220,221)
\.
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{4,22}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{4,22}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (1, 5, 't1', 'n', '[10,15)') ON CONFLICT (id) DO UPDATE SET code = EXCLUDED.code RETURNING id, code, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (1, 5, 't1', 'n', '[10,15)') ON CONFLICT (id) DO UPDATE SET code = EXCLUDED.code RETURNING id, code, note;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO shop VALUES (23, 5, 't5', 'n', '[230,231)') ON CONFLICT DO NOTHING RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{5,23}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{5,23}');
\c
SET session_replication_role = replica;
INSERT INTO shop_p VALUES (23, 5, 't5', 'n', '[230,231)') ON CONFLICT DO NOTHING RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{5,23}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{5,23}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
MERGE INTO shop s USING (VALUES (4, 44), (13, 13)) v(id, code) ON s.id = v.id WHEN MATCHED THEN UPDATE SET code = v.code
   WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.code, 't' || v.id, 'n', int4range(v.id * 10, v.id * 10 + 5));
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{4,13}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{4,13}');
\c
SET session_replication_role = replica;
MERGE INTO shop_p s USING (VALUES (4, 44), (13, 13)) v(id, code) ON s.id = v.id WHEN MATCHED THEN UPDATE SET code = v.code
   WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.code, 't' || v.id, 'n', int4range(v.id * 10, v.id * 10 + 5));
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{4,13}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{4,13}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
INSERT INTO kids VALUES (50, 99) RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{50,99}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{50,99}');
\c
SET session_replication_role = replica;
INSERT INTO kids_p VALUES (50, 99) RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{50,99}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{50,99}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
UPDATE kids SET pid = 98 WHERE id = 1 RETURNING id, pid;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1,98}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1,98}');
\c
SET session_replication_role = replica;
UPDATE kids_p SET pid = 98 WHERE id = 1 RETURNING id, pid;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1,98}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1,98}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
UPDATE kids SET pid = 96 WHERE id = 50 RETURNING id, pid;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{50,96}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{50,96}');
\c
SET session_replication_role = replica;
UPDATE kids_p SET pid = 96 WHERE id = 50 RETURNING id, pid;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{50,96}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{50,96}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
DELETE FROM shop WHERE id = 7 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{7}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{7}');
\c
SET session_replication_role = replica;
DELETE FROM shop_p WHERE id = 7 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{7}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{7}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
DELETE FROM shop WHERE id = 8 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{8}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{8}');
\c
SET session_replication_role = replica;
DELETE FROM shop_p WHERE id = 8 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{8}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{8}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
DELETE FROM shop WHERE id = 5 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{5}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{5}');
\c
SET session_replication_role = replica;
DELETE FROM shop_p WHERE id = 5 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{5}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{5}');
\c
SET rowbranch.branch = 'main';
SET session_replication_role = replica;
DELETE FROM shop WHERE id = 6 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{6}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{6}');
\c
SET session_replication_role = replica;
DELETE FROM shop_p WHERE id = 6 RETURNING id;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{6}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{6}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
TRUNCATE shop;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1}');
\c
SET session_replication_role = replica;
TRUNCATE shop_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1}');
\c
SET rowbranch.branch = 'f';
SET session_replication_role = replica;
TRUNCATE kids;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE id = ANY ('{1,2,50}');
\c
SET rowbranch.branch = 'f';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE id = ANY ('{1,2,50}');
\c
SET session_replication_role = replica;
TRUNCATE kids_p;
\c
WITH gone AS (DELETE FROM seen RETURNING n, what) SELECT coalesce(string_agg(what, ' | ' ORDER BY n), 'no trigger') FROM gone;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE id = ANY ('{1,2,50}');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE id = ANY ('{1,2,50}');
\c
SET rowbranch.branch = 'f';
SELECT concat_ws(':', id, code, tag, note) FROM shop WHERE id IN (3, 71);
\c
SET rowbranch.branch = 'f';
SELECT string_agg(id::text, ',' ORDER BY id) FROM shop WHERE id IN (5, 6);
\c
SET session_replication_role = replica;
SELECT rowbranch.merge('f');
\c
DELETE FROM pk WHERE id = 2 RETURNING id;
\c
DELETE FROM pk_p WHERE id = 2 RETURNING id;
\c
SET session_replication_role = replica;
SELECT rowbranch.merge('f');
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(concat_ws(':', id, code, tag, note, span), ',' ORDER BY id), 'none') FROM shop_p WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM kids_p WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM pk WHERE true;
\c
SET rowbranch.branch = 'main';
SELECT coalesce(string_agg(id || ':' || pid, ',' ORDER BY id), 'none') FROM pk_p WHERE true;
\c :"testdb" :"boot"
SET client_min_messages = warning;
DROP DATABASE rb_replica_role;
