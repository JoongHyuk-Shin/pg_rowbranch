import importlib.util
import subprocess
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w14 = load("rb_w14")
sun2 = w14.sun2
last = w14.last
rb = w14.rb
apps = w14.apps
nxt = w14.nxt

CLEAR = "DELETE FROM {t}_log; "
LOG = " SELECT line FROM {t}_log ORDER BY seq;"
LOG_SORTED = " SELECT line FROM {t}_log ORDER BY line;"

SEEN = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, amount int, rowbranch_seen int DEFAULT 7, low text);\n"
        "INSERT INTO {t} (id, code, amount, low) VALUES (1, 10, 1, 'l1'), (2, 20, 1, 'New2'), (3, 30, 1, 'l3');\n"
        "CREATE UNIQUE INDEX {t}_low ON {t} (lower(low)) WHERE amount > 0;\n")
SEEN_COLUMN = [
    ("f", "INSERT INTO {t} (id, code, amount, low) VALUES (1320, 13200, 1, 'l12'), (1321, 13201, 1, 'NEW2') "
          "ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'x' RETURNING *;"),
    (None, "INSERT INTO {t} (id, code, amount, low) VALUES (30, 300, 1, 'l30'), (31, 301, 1, 'L1') "
           "ON CONFLICT (lower(low)) WHERE amount > 0 DO UPDATE SET low = excluded.low || 'y', rowbranch_seen = {t}.rowbranch_seen + 1 RETURNING *;"),
    ("f", "INSERT INTO {t} (id, code, amount, rowbranch_seen, low) VALUES (1322, 30, 1, 9, 'other') "
          "ON CONFLICT (code) DO UPDATE SET rowbranch_seen = excluded.rowbranch_seen RETURNING id, rowbranch_seen;"),
    ("f", "INSERT INTO {t} (id, code, amount, low) VALUES (1323, 13203, 1, 'L12') ON CONFLICT DO NOTHING RETURNING id;"),
    ("f", "SELECT id, rowbranch_seen, low FROM {t} WHERE id IN (2, 3, 1320, 1321, 1322, 1323) ORDER BY id;"),
    (None, "SELECT id, rowbranch_seen, low FROM {t} WHERE id IN (1, 30, 31) ORDER BY id;"),
]

SCHEMAS = ("CREATE ROLE eve;\nCREATE SCHEMA eve;\nCREATE SCHEMA postgres;\n"
           "CREATE TABLE eve.src (a text);\nINSERT INTO eve.src VALUES ('eve');\n"
           "CREATE TABLE postgres.src (a text);\nINSERT INTO postgres.src VALUES ('postgres');\n"
           "CREATE FUNCTION eve.pick() RETURNS text LANGUAGE sql AS $$ SELECT 'eve' $$;\n"
           "CREATE FUNCTION postgres.pick() RETURNS text LANGUAGE sql AS $$ SELECT 'postgres' $$;\n"
           "GRANT USAGE ON SCHEMA eve, postgres TO eve;\nGRANT SELECT ON eve.src, postgres.src TO eve;\n")
PATHED = ("CREATE TABLE public.{t} (id int PRIMARY KEY, code int UNIQUE, tag text);\n"
          "INSERT INTO public.{t} VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');\n"
          "GRANT SELECT, INSERT, UPDATE, DELETE ON public.{t} TO eve;\n")
EVE = "SET ROLE eve; SET search_path = \"$user\", public; "
USER_SCHEMA = [
    (None, EVE + "INSERT INTO public.{t} SELECT 9, 90, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;"),
    ("f", EVE + "INSERT INTO public.{t} SELECT 1009, 10090, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;"),
    (None, EVE + "INSERT INTO public.{t} SELECT 1, 11, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;"),
    (None, EVE + "INSERT INTO public.{t} VALUES (12, 120, pick()) ON CONFLICT (code) DO NOTHING RETURNING tag;"),
    ("f", EVE + "INSERT INTO public.{t} VALUES (2, 21, 'x') ON CONFLICT (id) DO UPDATE SET tag = pick() RETURNING tag;"),
    (None, "CREATE VIEW public.{t}_v AS SELECT id, code, tag FROM public.{t}; GRANT SELECT, INSERT, UPDATE ON public.{t}_v TO eve;"),
    (None, EVE + "INSERT INTO public.{t}_v SELECT 13, 130, a FROM src ON CONFLICT (code) DO NOTHING RETURNING tag;"),
    ("f", EVE + "INSERT INTO public.{t}_v SELECT 1013, 10130, a FROM src ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING tag;"),
    (None, EVE + "UPDATE public.{t} SET tag = (SELECT a FROM src) || '!' WHERE id = 3 RETURNING tag;"),
    ("f", EVE + "DELETE FROM public.{t} WHERE id = 1013 AND tag = (SELECT a FROM src) RETURNING id;"),
    (None, EVE + "MERGE INTO public.{t} m USING (SELECT a FROM src) s ON m.id = 9 WHEN MATCHED THEN UPDATE SET tag = s.a || '?' RETURNING m.tag;"),
]

VISITOR = "CREATE ROLE visitor;\n"
ADDED = ("CREATE TABLE {t} (id int PRIMARY KEY, a int, b text, c int);\n"
         "INSERT INTO {t} SELECT k, k, 'b' || k, k FROM generate_series(1, 12) k;\n"
         "GRANT SELECT, INSERT, UPDATE, DELETE ON {t} TO visitor;\n")
VISIT = "SET ROLE visitor; "
ADDED_COLUMN_POLICY = [
    (None, "ALTER TABLE {t} ADD COLUMN zebra int DEFAULT 5;"),
    (None, "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;"),
    (None, "CREATE POLICY {t}_p ON {t} USING (zebra > 3) WITH CHECK (zebra < 900);"),
    (None, VISIT + "UPDATE {t} SET zebra = zebra + 1 WHERE id < 3 RETURNING id, zebra;"),
    ("f", VISIT + "UPDATE {t} SET zebra = zebra + 2 WHERE id IN (7, 8) RETURNING id, zebra;"),
    (None, VISIT + "DELETE FROM {t} WHERE zebra = 5 AND id = 4 RETURNING id;"),
    ("f", VISIT + "DELETE FROM {t} WHERE zebra = 5 AND id = 9 RETURNING id;"),
    (None, VISIT + "SELECT id, zebra FROM {t} WHERE id IN (1, 2, 3, 4, 5) ORDER BY id;"),
    (None, VISIT + "INSERT INTO {t} VALUES (20, 20, 'b20', 20, 1000);"),
    ("f", VISIT + "INSERT INTO {t} VALUES (1021, 21, 'b21', 21, 6) RETURNING zebra;"),
    (None, VISIT + "UPDATE {t} SET zebra = 2 WHERE id = 5;"),
    (None, VISIT + "SELECT count(*) FROM {t} WHERE id = 5;"),
    ("f", VISIT + "UPDATE {t} SET b = 'seen' WHERE zebra > 4 AND id BETWEEN 10 AND 11 RETURNING id, b;"),
    (None, "ALTER TABLE {t} ADD COLUMN yak text DEFAULT 'y';"),
    (None, "CREATE POLICY {t}_q ON {t} AS RESTRICTIVE FOR UPDATE USING (yak = 'y');"),
    (None, VISIT + "UPDATE {t} SET yak = 'z' WHERE id = 6 RETURNING id, yak;"),
    (None, VISIT + "UPDATE {t} SET c = c + 1 WHERE id = 6 AND yak = 'y' RETURNING id, c;"),
    ("f", VISIT + "UPDATE {t} SET c = c + 1 WHERE id = 12 RETURNING id, c;"),
]

ACTIONS = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
           "INSERT INTO {t} SELECT k, 'p' FROM generate_series(1, 40) k;\n"
           "CREATE TABLE {t}_c1 (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE CASCADE);\n"
           "CREATE TABLE {t}_c2 (id int PRIMARY KEY, pid int REFERENCES {t} ON DELETE SET NULL);\n"
           "CREATE TABLE {t}_c3 (id int PRIMARY KEY, pid int DEFAULT 1 REFERENCES {t} ON DELETE SET DEFAULT);\n")
INSERTED_IN_WITH = [
    (None, "WITH i AS (INSERT INTO {t}_c1 VALUES (110, 10) RETURNING id) DELETE FROM {t} WHERE id = 10 RETURNING id;"),
    ("f", "WITH i AS (INSERT INTO {t}_c1 VALUES (1120, 20) RETURNING id) DELETE FROM {t} WHERE id = 20 RETURNING id;"),
    (None, "WITH i AS (INSERT INTO {t}_c2 VALUES (111, 11) RETURNING id) DELETE FROM {t} WHERE id = 11 RETURNING id;"),
    ("f", "WITH i AS (INSERT INTO {t}_c2 VALUES (1121, 21) RETURNING id) DELETE FROM {t} WHERE id = 21 RETURNING id;"),
    (None, "WITH i AS (INSERT INTO {t}_c3 VALUES (112, 12) RETURNING id) DELETE FROM {t} WHERE id = 12 RETURNING id;"),
    ("f", "WITH i AS (INSERT INTO {t}_c3 VALUES (1122, 22) RETURNING id) DELETE FROM {t} WHERE id = 22 RETURNING id;"),
    (None, "SELECT 'c1', id, pid FROM {t}_c1 WHERE id < 1000 UNION ALL SELECT 'c2', id, pid FROM {t}_c2 WHERE id < 1000 "
           "UNION ALL SELECT 'c3', id, pid FROM {t}_c3 WHERE id < 1000 ORDER BY 1, 2;"),
    ("f", "SELECT 'c1', id, pid FROM {t}_c1 WHERE id > 1000 UNION ALL SELECT 'c2', id, pid FROM {t}_c2 WHERE id > 1000 "
          "UNION ALL SELECT 'c3', id, pid FROM {t}_c3 WHERE id > 1000 ORDER BY 1, 2;"),
]

TAGGED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int, tag text UNIQUE);\n"
          "INSERT INTO {t} VALUES (1, 10, 'm1'), (2, 20, 'm2'), (3, 30, 'm3'), (4, 40, 'm4');\n"
          "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
          "CREATE FUNCTION {t}_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "INSERT INTO {t}_log (line) VALUES ('after ' || TG_OP || ' ' || NEW.id::text || ' ' || NEW.tag); RETURN NULL; END $$;\n"
          "CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();\n")


def two(first: str, first_action: str, second: str, second_action: str) -> str:
    return ("WITH a AS (INSERT INTO {t} VALUES (" + first + ") ON CONFLICT (id) " + first_action + " RETURNING id), "
            "b AS (INSERT INTO {t} VALUES (" + second + ") ON CONFLICT (id) " + second_action + " RETURNING id) "
            "SELECT (SELECT count(*) FROM a), (SELECT count(*) FROM b);")


NOTHING = "DO NOTHING"
TWO_UPSERTS = [
    ("f", CLEAR + two("1120, 120, 'm3'", NOTHING, "1121, 121, 'z'", NOTHING) + LOG_SORTED),
    (None, CLEAR + two("130, 130, 'm2'", NOTHING, "131, 131, 'y'", NOTHING) + LOG_SORTED),
    ("f", CLEAR + two("1140, 140, 'f1'", NOTHING, "1141, 141, 'f2'", NOTHING) + LOG_SORTED),
    (None, CLEAR + two("150, 150, 'k1'", "DO UPDATE SET tag = excluded.tag", "1, 11, 'k2'", "DO UPDATE SET tag = excluded.tag || '!'") + LOG_SORTED),
    ("f", CLEAR + two("2, 0, 'u1'", "DO UPDATE SET code = {t}.code + 1", "3, 0, 'u2'", "DO UPDATE SET code = {t}.code + 1") + LOG_SORTED),
    (None, CLEAR + two("160, 160, 'same'", NOTHING, "161, 161, 'same'", NOTHING) + LOG_SORTED),
    ("f", CLEAR + two("1160, 160, 'same2'", NOTHING, "1161, 161, 'same2'", NOTHING) + LOG_SORTED),
    (None, "SELECT id, code, tag FROM {t} WHERE id IN (1, 130, 131, 150, 160, 161) ORDER BY id;"),
    ("f", "SELECT id, code, tag FROM {t} WHERE id IN (2, 3, 1120, 1121, 1140, 1141, 1160, 1161) ORDER BY id;"),
]

ROW_TYPED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text);\n"
             "INSERT INTO {t} VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');\n"
             "CREATE FUNCTION {t}_all() RETURNS SETOF {t} LANGUAGE plpgsql AS $$ BEGIN RETURN QUERY SELECT * FROM {t} ORDER BY id; END $$;\n"
             "CREATE FUNCTION {t}_one(k int) RETURNS {t} LANGUAGE sql AS $$ SELECT * FROM {t} WHERE id = k $$;\n"
             "CREATE FUNCTION {t}_label(r {t}) RETURNS text LANGUAGE sql AS $$ SELECT r.id::text || ':' || r.note $$;\n"
             "CREATE FUNCTION {t}_bump(r {t}) RETURNS {t} LANGUAGE plpgsql AS $$ BEGIN r.code := r.code + 1; RETURN r; END $$;\n"
             "CREATE FUNCTION {t}_total() RETURNS bigint LANGUAGE plpgsql AS $$ DECLARE r {t}%ROWTYPE; total bigint := 0; "
             "BEGIN FOR r IN SELECT * FROM {t} LOOP total := total + r.code; END LOOP; RETURN total; END $$;\n")
ROW_TYPE_FUNCTIONS = [
    (None, "SELECT id, code, note FROM {t}_all();"),
    (None, "SELECT {t}_total();"),
    (None, "SELECT count(*) FROM {t}_all() x JOIN {t} y USING (id);"),
    ("f", "INSERT INTO {t} VALUES (1004, 10040, 'f') RETURNING id;"),
    ("f", "SELECT id, note FROM {t}_all() WHERE id IN (1, 1004);"),
    (None, "SELECT x.id, x.note FROM {t}_one(2) x;"),
    (None, "SELECT {t}_label(s) FROM {t} s WHERE s.id <= 3 ORDER BY s.id;"),
    ("f", "SELECT {t}_label(s) FROM {t} s WHERE s.id IN (3, 1004) ORDER BY s.id;"),
    (None, "SELECT (q.b).code FROM (SELECT {t}_bump(s) AS b FROM {t} s WHERE s.id = 1) q;"),
    (None, "INSERT INTO {t} SELECT 5, 50, note FROM {t}_all() WHERE id = 1 RETURNING id;"),
    (None, "CREATE FUNCTION {t}_late() RETURNS SETOF {t} LANGUAGE sql AS $$ SELECT * FROM {t} ORDER BY id $$;"),
    (None, "SELECT count(*) FROM {t}_late() WHERE id <= 5;"),
    (None, "SELECT {t}_label(l) FROM {t}_late() l WHERE l.id = 2;"),
]

DROPPED = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
           "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 8) k;\n"
           "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
           "CREATE FUNCTION {t}_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "INSERT INTO {t}_log (line) VALUES ('before ' || TG_OP || ' ' || TG_LEVEL); RETURN NEW; END $$;\n"
           "CREATE FUNCTION {t}_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "INSERT INTO {t}_log (line) VALUES ('after ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$;\n"
           "CREATE TRIGGER {t}_b BEFORE INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_before();\n"
           "CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();\n"
           "CREATE TRIGGER {t}_s AFTER INSERT ON {t} FOR EACH STATEMENT EXECUTE FUNCTION {t}_after();\n")
DROPPED_FUNCTIONS = [
    (None, "COMMENT ON TRIGGER {t}_b ON {t} IS '{t} before';"),
    (None, "SELECT count(*) FROM pg_description WHERE description = '{t} before';"),
    (None, CLEAR + "INSERT INTO {t} VALUES (9, 'n9') RETURNING id;" + LOG),
    (None, "DROP FUNCTION {t}_after();"),
    (None, "DROP FUNCTION {t}_after() CASCADE;"),
    (None, CLEAR + "INSERT INTO {t} VALUES (10, 'n10') RETURNING id;" + LOG),
    ("f", CLEAR + "UPDATE {t} SET note = 'f' WHERE id = 2 RETURNING id;" + LOG),
    ("f", CLEAR + "DELETE FROM {t} WHERE id = 3 RETURNING id;" + LOG),
    (None, "DROP FUNCTION {t}_before() CASCADE;"),
    (None, CLEAR + "UPDATE {t} SET note = 'm' WHERE id = 4 RETURNING id;" + LOG),
    ("f", CLEAR + "INSERT INTO {t} VALUES (1011, 'f11') RETURNING id;" + LOG),
    (None, "CREATE FUNCTION {t}_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "INSERT INTO {t}_log (line) VALUES ('again ' || TG_OP || ' ' || TG_LEVEL); RETURN NULL; END $$; "
           "CREATE TRIGGER {t}_a AFTER UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();"),
    (None, CLEAR + "UPDATE {t} SET note = 'again' WHERE id = 5 RETURNING id;" + LOG),
]

GROWING = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int);\n"
           "INSERT INTO {t} VALUES (1, 1), (2, 3), (3, 9);\n"
           "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
           "CREATE FUNCTION {t}_grow() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
           "INSERT INTO {t}_log (line) VALUES (TG_OP || ' ' || NEW.id::text || ' ' || NEW.qty::text); "
           "IF NEW.qty < 5 THEN UPDATE {t} SET qty = qty + 1 WHERE id = NEW.id; END IF; RETURN NULL; END $$;\n"
           "CREATE TRIGGER {t}_g AFTER INSERT OR UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_grow();\n")
OWN_ROW_UPDATES = [
    (None, CLEAR + "INSERT INTO {t} (id, qty) VALUES (63, 3) RETURNING id;" + LOG),
    ("f", CLEAR + "INSERT INTO {t} (id, qty) VALUES (1064, 2) RETURNING id;" + LOG),
    (None, CLEAR + "UPDATE {t} SET qty = 2 WHERE id = 3 RETURNING id;" + LOG),
    ("f", CLEAR + "UPDATE {t} SET qty = 2 WHERE id = 2 RETURNING id;" + LOG),
    (None, CLEAR + "INSERT INTO {t} (id, qty) VALUES (65, 1), (66, 4), (67, 8) RETURNING id;" + LOG_SORTED),
    (None, CLEAR + "INSERT INTO {t} VALUES (1, 0) ON CONFLICT (id) DO UPDATE SET qty = 0 RETURNING id;" + LOG),
    ("f", CLEAR + "INSERT INTO {t} VALUES (1068, 4) ON CONFLICT (id) DO NOTHING RETURNING id;" + LOG),
    (None, CLEAR + "MERGE INTO {t} m USING (VALUES (69, 3)) v(id, qty) ON m.id = v.id WHEN NOT MATCHED THEN INSERT VALUES (v.id, v.qty) "
           "RETURNING m.id;" + LOG),
    (None, "SELECT id, qty FROM {t} WHERE id IN (1, 3, 63, 65, 66, 67, 69) ORDER BY id;"),
    ("f", "SELECT id, qty FROM {t} WHERE id IN (2, 1064, 1068) ORDER BY id;"),
]

ENUM_KEYED = ("CREATE TYPE {t}_mark AS ENUM ('10', '20', '30', '40');\n"
              "CREATE FUNCTION {t}_num(m {t}_mark) RETURNS int LANGUAGE sql IMMUTABLE AS $$ SELECT (m::text)::int $$;\n"
              "CREATE CAST ({t}_mark AS int) WITH FUNCTION {t}_num({t}_mark) AS IMPLICIT;\n"
              "CREATE TABLE {t} (id {t}_mark PRIMARY KEY, note text);\n"
              "INSERT INTO {t} VALUES ('10', 'a'), ('20', 'b');\n")
ENUM_KEY_CAST = [
    (None, "INSERT INTO {t} VALUES ('30', 'c') RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES ('40', 'd') RETURNING id;"),
    (None, "UPDATE {t} SET note = 'A' WHERE id = '10' RETURNING id, note;"),
    ("f", "UPDATE {t} SET note = 'B' WHERE id = '20' RETURNING id, note;"),
    (None, "DELETE FROM {t} WHERE id = '30' RETURNING id;"),
    (None, "INSERT INTO {t} VALUES ('10', 'dup');"),
    ("f", "SELECT id + 1 FROM {t} WHERE id = '20';"),
    (None, "INSERT INTO {t} VALUES ('30', 'again') ON CONFLICT (id) DO UPDATE SET note = 'up' RETURNING id, note;"),
]

BOB = "CREATE ROLE bob;\n"
WATCHED = ("CREATE TABLE {t} (id int PRIMARY KEY, pid int, note text);\n"
           "INSERT INTO {t} SELECT k * 100 + n, 5, 'n' FROM generate_series(7, 8) k, generate_series(0, 9) n;\n"
           "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\n"
           "CREATE POLICY {t}_p ON {t} USING (pid < 20) WITH CHECK (pid < 10);\n"
           "GRANT SELECT, UPDATE, DELETE ON {t} TO bob;\n")
OWN_ROWS = "INSERT INTO {t} SELECT 900 + n, 5, 'n' FROM generate_series(0, 9) n;"
AS_BOB = "SET ROLE bob; "
HIDING_PAIRS = [
    ("UPDATE {t} SET pid = 25 WHERE id = {k}00;", AS_BOB + "DELETE FROM {t} WHERE id = {k}00 RETURNING id, pid, note;"),
    ("UPDATE {t} SET pid = 25 WHERE id = {k}01;", AS_BOB + "UPDATE {t} SET note = 'bob' WHERE id = {k}01 RETURNING id, pid, note;"),
    ("UPDATE {t} SET pid = 25 WHERE id = {k}02;", AS_BOB + "UPDATE {t} SET pid = 5 WHERE id = {k}02 RETURNING id, pid, note;"),
    ("UPDATE {t} SET pid = 15 WHERE id = {k}03;", AS_BOB + "UPDATE {t} SET note = 'bob' WHERE id = {k}03 RETURNING id, pid, note;"),
    ("DELETE FROM {t} WHERE id = {k}04;", AS_BOB + "UPDATE {t} SET note = 'bob' WHERE id = {k}04 RETURNING id, pid, note;"),
    ("UPDATE {t} SET pid = 25 WHERE id = {k}05;", AS_BOB + "SELECT id, pid, note FROM {t} WHERE id = {k}05 FOR UPDATE;"),
]
HIDING_KEYS = [("main", "7"), ("f", "8"), ("f", "9")]
HIDING_READ = "SELECT id, pid, note FROM {t} WHERE id = {k}0{n};"

KEEPER = "CREATE ROLE keeper;\nCREATE SCHEMA own AUTHORIZATION keeper;\n"
PAYLOAD = '"$b$;ALTER ROLE keeper CREATEROLE;SELECT $b$"'
DOLLAR_TABLES = ("SET ROLE keeper;\n"
                 "CREATE TABLE own.{t} (" + PAYLOAD + " int PRIMARY KEY, n int);\n"
                 "CREATE TABLE own.{t}_kids (id int PRIMARY KEY, pid int REFERENCES own.{t});\n"
                 "INSERT INTO own.{t} VALUES (1, 1), (2, 2);\nINSERT INTO own.{t}_kids VALUES (1, 1);\n"
                 "CREATE TABLE own.{t}_two (\"$b$\" int PRIMARY KEY, n int);\n"
                 "CREATE TABLE own.{t}_two_kids (id int PRIMARY KEY, \"$b$\" int REFERENCES own.{t}_two);\n"
                 "INSERT INTO own.{t}_two VALUES (1, 1), (2, 2);\nINSERT INTO own.{t}_two_kids VALUES (1, 1);\nRESET ROLE;\n")
DOLLAR_ENABLES = [
    ("SET check_function_bodies = off; ", "shop"),
    ("SET check_function_bodies = off; ", "shop_kids"),
    ("", "shop_two"),
    ("", "shop_two_kids"),
]
DOLLAR_WRITES = [
    (None, "INSERT INTO own.{t}_two_kids VALUES (5, 99);"),
    (None, "DELETE FROM own.{t}_two WHERE \"$b$\" = 1;"),
    ("f", "INSERT INTO own.{t}_two VALUES (1007, 7) RETURNING \"$b$\";"),
    ("f", "INSERT INTO own.{t}_two_kids VALUES (1007, 1007) RETURNING id;"),
    ("f", "DELETE FROM own.{t}_two WHERE \"$b$\" = 1007;"),
    (None, "UPDATE own.{t} SET n = n + 1 WHERE " + PAYLOAD + " = 2 RETURNING n;"),
    (None, "DELETE FROM own.{t} WHERE " + PAYLOAD + " = 1;"),
    ("f", "INSERT INTO own.{t}_kids VALUES (1002, 2) RETURNING pid;"),
    ("f", "INSERT INTO own.{t}_kids VALUES (1003, 3);"),
]
DOLLAR_SUFFIXES = ["", "_kids", "_two", "_two_kids"]

REPLICA = "SET session_replication_role = replica; "
REPLICA_ROLE = [
    (None, REPLICA + CLEAR + "INSERT INTO {t} VALUES (9, 90, 'r9') RETURNING id;" + LOG),
    ("f", REPLICA + CLEAR + "INSERT INTO {t} VALUES (1010, 100, 'r10') RETURNING id;" + LOG),
    ("f", REPLICA + "UPDATE {t} SET code = 21 WHERE id = 2 RETURNING id, code;"),
    (None, REPLICA + "DELETE FROM {t} WHERE id = 3 RETURNING id;"),
    (None, REPLICA + "INSERT INTO {t} VALUES (11, 110, 'm1');"),
    ("f", REPLICA + "INSERT INTO {t} VALUES (1012, 120, 'm4');"),
    (None, "SELECT id, code, tag FROM {t} WHERE id IN (1, 3, 9, 11) ORDER BY id;"),
    ("f", "SELECT id, code, tag FROM {t} WHERE id IN (2, 4, 1010, 1012) ORDER BY id;"),
]

SPILLED = "CREATE TABLE {t} (id int PRIMARY KEY, note text);\nINSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 30000) k;\n"
SPILLS = [
    (None, "INSERT INTO {t} SELECT k, 'm' || k FROM generate_series(100001, 180001) k;"),
    ("f", "INSERT INTO {t} SELECT k, 'f' || k FROM generate_series(200001, 280001) k;"),
    (None, "BEGIN; INSERT INTO {t} SELECT k, 'r' || k FROM generate_series(400001, 480001) k; ROLLBACK;"),
    ("f", "SET work_mem = '64kB'; UPDATE {t} SET note = note || '!' WHERE id <= 15000;"),
    (None, "SET work_mem = '64kB'; INSERT INTO {t} SELECT k, 's' || k FROM generate_series(300001, 320000) k;"),
    ("f", "SET work_mem = '64kB'; DELETE FROM {t} WHERE id BETWEEN 200001 AND 220000;"),
    (None, "SELECT count(*), sum(length(note)) FROM {t} WHERE id BETWEEN 100001 AND 180001 OR id > 300000;"),
    ("f", "SELECT count(*), sum(length(note)) FROM {t} WHERE id <= 15000 OR id BETWEEN 200001 AND 280001;"),
]

UPGRADED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, qty int CHECK (qty >= 0), note text);\n"
            "INSERT INTO {t} SELECT k, k * 10, k, 'n' || k FROM generate_series(1, 6) k;\n"
            "CREATE TABLE {t}_items (id int PRIMARY KEY, shop_id int REFERENCES {t} ON DELETE CASCADE, label text);\n"
            "INSERT INTO {t}_items VALUES (1, 1, 'i1'), (2, 2, 'i2'), (4, 4, 'i4');\n"
            "CREATE INDEX {t}_note ON {t} (note);\n")
BEFORE_UPGRADE = [
    (None, "UPDATE {t} SET note = 'main' WHERE id = 1 RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (1007, 10070, 7, 'f7') RETURNING id;"),
    ("f", "UPDATE {t} SET qty = qty + 10 WHERE id = 2 RETURNING qty;"),
    ("f", "INSERT INTO {t}_items VALUES (1003, 1007, 'f3') RETURNING id;"),
]
AFTER_UPGRADE = [
    (None, "SELECT id, qty, note FROM {t} WHERE id IN (1, 3) ORDER BY id;"),
    ("f", "SELECT id, qty, note FROM {t} WHERE id IN (2, 1007) ORDER BY id;"),
    ("f", "SELECT id, shop_id FROM {t}_items WHERE id = 1003;"),
    (None, "INSERT INTO {t} VALUES (8, 10, 1, 'dup code');"),
    ("f", "INSERT INTO {t} VALUES (1009, 10070, 1, 'dup on f');"),
    (None, "INSERT INTO {t} VALUES (8, 80, -1, 'negative');"),
    (None, "INSERT INTO {t}_items VALUES (5, 999, 'orphan');"),
    ("f", "INSERT INTO {t}_items VALUES (1005, 999, 'orphan');"),
    (None, "DELETE FROM {t} WHERE id = 4 RETURNING id;"),
    (None, "SELECT count(*) FROM {t}_items WHERE id = 4;"),
    ("f", "DELETE FROM {t} WHERE id = 1007 RETURNING id;"),
    ("f", "SELECT count(*) FROM {t}_items WHERE id = 1003;"),
    ("f", "INSERT INTO {t} VALUES (1010, 10100, 1, 'f10') RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (9, 90, 9, 'n9') ON CONFLICT (code) DO UPDATE SET note = 'up' RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (10, 30, 9, 'x') ON CONFLICT (code) DO UPDATE SET note = 'up' RETURNING id, note;"),
    (None, "ALTER TABLE {t} ADD COLUMN extra int DEFAULT 3;"),
    ("f", "UPDATE {t} SET extra = 4 WHERE id = 5 RETURNING id, extra;"),
    ("g", "INSERT INTO {t} VALUES (2011, 20110, 1, 'g11', 5) RETURNING id;"),
    ("g", "INSERT INTO {t} VALUES (2012, 20, 1, 'dup on g', 5);"),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w15b.py <{'|'.join(CHECKS)}>", file=sys.stderr)
        return 2
    name = sys.argv[1]
    cluster = rb.Cluster(with_extension=True)
    try:
        cluster.open()
        CHECKS[name](cluster)
    except rb.JudgeFailure as failure:
        print(f"FAIL {name}: {failure}")
        return 1
    finally:
        cluster.close()
    print(f"PASS {name}")
    return 0


def check_seen_column(cluster: "rb.Cluster") -> None:
    try:
        sun2.flat_twin(cluster, "", SEEN, [""], SEEN_COLUMN, 4,
                       "statements on a table with a column named rowbranch_seen, most of them INSERT ... ON CONFLICT")
    except rb.JudgeFailure as failure:
        if "without an SQLSTATE" not in str(failure):
            raise
        raise rb.JudgeFailure("a statement on a table with a column named rowbranch_seen ended without an SQLSTATE (the list begins with, on branch f, `"
                              + SEEN_COLUMN[0][1].format(t="shop") + "`): " + str(failure)[-1500:]) from failure


def check_user_schema(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, SCHEMAS, PATHED, [""], USER_SCHEMA, 4,
                   "statements by role eve under search_path \"$user\", public, each with an unqualified name (table src or function pick) that "
                   "exists in schema eve and in the schema named after the role that owns the extension")


def check_added_column_policy(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, VISITOR, ADDED, [""], ADDED_COLUMN_POLICY, 5,
                   "statements on a table whose policies read columns that ALTER TABLE added after rowbranch.enable(), most of them by a role "
                   "the policies apply to")


def check_inserted_in_with(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", ACTIONS, ["", "_c1", "_c2", "_c3"], INSERTED_IN_WITH, 4,
                   "statements, most of them a DELETE of a referenced row whose WITH inserts a row that references it, under ON DELETE CASCADE, "
                   "SET NULL and SET DEFAULT")


def check_two_upserts(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TAGGED, [""], TWO_UPSERTS, 5,
                   "statements, most of them two INSERT ... ON CONFLICT (id) on one table inside one WITH; each returns the log of the table's "
                   "AFTER row trigger")


def check_row_type_functions(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", ROW_TYPED, [""], ROW_TYPE_FUNCTIONS, 3,
                   "statements that call functions made before rowbranch.enable() whose result or argument is the table's row type")


def check_dropped_trigger_functions(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", DROPPED, [""], DROPPED_FUNCTIONS, 3,
                   "statements, among them COMMENT ON TRIGGER and DROP FUNCTION ... CASCADE of the functions of the table's triggers; "
                   "the writes return the trigger log")


def check_own_row_updates(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", GROWING, [""], OWN_ROW_UPDATES, 4,
                   "statements on a table whose AFTER INSERT OR UPDATE row trigger updates the row it fired for; the writes return the trigger log")


def check_enum_key_cast(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", ENUM_KEYED, [""], ENUM_KEY_CAST, 3,
                   "statements on a table whose primary key is an enum type with an implicit cast to int")


def check_hidden_after_wait(cluster: "rb.Cluster") -> None:
    cluster.ok(BOB + WATCHED.format(t="shop") + WATCHED.format(t="twin"))
    sun2.enable(cluster, ["shop"], ["f"])
    cluster.ok(OWN_ROWS.format(t="twin"))
    cluster.ok(OWN_ROWS.format(t="shop"), "f")
    differences: list[str] = []
    for branch, key in HIDING_KEYS:
        for number, (first, second) in enumerate(HIDING_PAIRS):
            read = HIDING_READ.replace("{k}", key).replace("{n}", str(number))
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), second.replace("{k}", key), read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then "
                                   f"`{second.replace('{k}', key).replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from a plain table in {len(HIDING_PAIRS) * len(HIDING_KEYS)} pairs of sessions on a "
              "table under row-level security: the first, a superuser, changes a row and stays uncommitted, the second, role bob under the policy "
              "USING (pid < 20) WITH CHECK (pid < 10), then writes or locks that row and waits (shop is the enabled table; rows 7xx are written on "
              "main, 8xx on branch f where f inherits them, 9xx on f where f inserted them): " + "; ".join(differences))


def check_plain_side_race(cluster: "rb.Cluster") -> None:
    w13 = w14.w13
    cluster.ok(w13.SIDES.format(t="shop") + w13.SIDES.format(t="twin"))
    sun2.enable(cluster, ["shop"], ["f"])
    differences: list[str] = []
    for branch, key in w13.SIDE_KEYS.items():
        for number, (first, second) in enumerate(w13.SIDE_PAIRS):
            read = w13.SIDE_READ.replace("{k}", key).replace("{n}", str(number))
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), second.replace("{k}", key), read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then "
                                   f"`{second.replace('{k}', key).replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(w13.SIDE_PAIRS) * len(w13.SIDE_KEYS)} pairs of sessions "
              "that write the two sides of one foreign key, the second while the first is uncommitted (shop is the enabled table; shop_kids, "
              "which references it, stays a plain table): " + "; ".join(differences))


def check_replica_role(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TAGGED, [""], REPLICA_ROLE, 4,
                   "statements under session_replication_role = replica on a table with a unique column and an AFTER row trigger; "
                   "the first two return the trigger log")


def check_spilled_writes(cluster: "rb.Cluster") -> None:
    cluster.ok(SPILLED.format(t="shop") + SPILLED.format(t="twin"))
    sun2.enable(cluster, ["shop"], ["f"])
    problems = []
    for branch, statement in SPILLS:
        expected = cluster.run(statement.format(t="twin"))
        actual = cluster.run(statement.format(t="shop"), branch)
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            problems.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: a plain table gives {expected.error or expected.rows!r}, "
                            f"the enabled table {apps.outcome(actual)}")
        warned = [line for line in actual.stderr.splitlines() if "WARNING" in line]
        if warned and "WARNING" not in expected.stderr:
            problems.append(f"`{statement.format(t='shop')}` on {branch or 'main'} sent the client {len(warned)} WARNING lines "
                            f"(SQLSTATE only; the first: {warned[0][-60:]}), a plain table none")
    rb.expect(not problems, f"{len(problems)} problems in {len(SPILLS)} statements that write 15,000 to 80,001 rows at once (shop is the enabled "
              "table; statements marked f ran on branch f; nothing is merged): " + "; ".join(problems))


def check_dollar_names(cluster: "rb.Cluster") -> None:
    cluster.ok(KEEPER + DOLLAR_TABLES.format(t="shop") + DOLLAR_TABLES.format(t="twin"))
    problems = []
    if not sun2.PLAIN:
        cluster.ok("CREATE EXTENSION pg_rowbranch;\nGRANT USAGE ON SCHEMA rowbranch TO keeper;\n"
                   "GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO keeper;\n")
        for setting, table in DOLLAR_ENABLES:
            done = cluster.run(f"SET ROLE keeper; {setting}SELECT rowbranch.enable('own.{table}');")
            if done.error:
                problems.append(f"`{setting}SELECT rowbranch.enable('own.{table}')` by keeper, the table's owner, raised {done.error}")
            if cluster.ok("SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';") != [["f"]]:
                problems.append(f"after `{setting}SELECT rowbranch.enable('own.{table}')` role keeper has CREATEROLE: a column name of its table "
                                "ran as a statement with the rights of the extension's owner")
                cluster.ok("ALTER ROLE keeper NOCREATEROLE;")
        cluster.ok("SELECT rowbranch.create_branch('f');")
    for branch, statement in DOLLAR_WRITES:
        expected = cluster.run(statement.format(t="twin"))
        actual = cluster.run(statement.format(t="shop"), branch)
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            problems.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: plain tables give {expected.error or expected.rows!r}, "
                            f"the enabled tables {apps.outcome(actual)}")
    if not sun2.PLAIN:
        merged = cluster.run("SELECT rowbranch.merge('f');")
        if merged.error:
            problems.append(f"rowbranch.merge('f') at the end: {merged.error}")
    for suffix in DOLLAR_SUFFIXES:
        expected = cluster.ok(f"SELECT to_jsonb(r) FROM own.twin{suffix} r ORDER BY 1;")
        actual = cluster.run(f"SELECT to_jsonb(r) FROM own.shop{suffix} r ORDER BY 1;")
        if actual.error or actual.rows != expected:
            problems.append(f"rows of own.shop{suffix} on main at the end: expected {expected!r}, got {apps.outcome(actual)}")
    if cluster.ok("SELECT rolcreaterole FROM pg_roles WHERE rolname = 'keeper';") != [["f"]]:
        problems.append("at the end role keeper has CREATEROLE")
    rb.expect(not problems, f"{len(problems)} problems with tables of role keeper whose primary key column is named "
              f"{PAYLOAD} (own.shop, referenced by own.shop_kids) or \"$b$\" (own.shop_two, referenced by own.shop_two_kids); keeper has USAGE "
              "on schema rowbranch and enables the first two with check_function_bodies off, the other two with the default: "
              + "; ".join(problems))


def upgrade(cluster: "rb.Cluster") -> None:
    old = cluster.data_dir
    cluster.tool("pg_ctl", "-D", str(old), "-m", "fast", "-w", "stop")
    cluster.data_dir = cluster.root / "data_upgraded"
    cluster.init()
    env = {key: value for key, value in cluster.env.items() if key not in ("PGHOST", "PGPORT", "PGDATABASE", "PGUSER")}
    done = subprocess.run(["pg_upgrade", "-b", str(cluster.pg / "bin"), "-B", str(cluster.pg / "bin"), "-d", str(old), "-D", str(cluster.data_dir),
                           "-U", "postgres", "-p", str(cluster.port + 1), "-P", str(cluster.port + 2)],
                          env=env, cwd=cluster.root, capture_output=True, text=True)
    if done.returncode != 0:
        logs = "".join(f"\n-- {path.name}:\n{path.read_text(errors='replace')[-1500:]}"
                       for path in sorted(cluster.data_dir.glob("pg_upgrade_output.d/*/log/*.log")) if "ERROR" in path.read_text(errors="replace")
                       or "FATAL" in path.read_text(errors="replace"))
        raise rb.JudgeFailure("pg_upgrade of a cluster with two enabled tables, a branch f and writes on main and on f, into a new cluster of "
                              f"the same PostgreSQL install, failed: {done.stdout[-900:]}{done.stderr[-600:]}{logs[-3000:]}")
    cluster.start()


def check_pg_upgrade(cluster: "rb.Cluster") -> None:
    cluster.ok(UPGRADED.format(t="shop") + UPGRADED.format(t="twin"))
    sun2.enable(cluster, ["shop", "shop_items"], ["f"])
    for branch, statement in BEFORE_UPGRADE:
        rb.expect_equal(cluster.ok(statement.format(t="shop"), branch), cluster.ok(statement.format(t="twin")), f"`{statement}` before pg_upgrade")
    upgrade(cluster)
    differences = []
    if not sun2.PLAIN:
        made = cluster.run("SELECT rowbranch.create_branch('g');")
        if made.error:
            differences.append(f"rowbranch.create_branch('g') after pg_upgrade: {made.error}")
    for branch, statement in AFTER_UPGRADE:
        expected = cluster.run(statement.format(t="twin"))
        actual = cluster.run(statement.format(t="shop"), branch)
        if (expected.error, expected.rows) != (actual.error, actual.rows):
            differences.append(f"`{statement.format(t='shop')}` on {branch or 'main'}: plain tables give {expected.error or expected.rows!r}, "
                               f"the enabled tables {apps.outcome(actual)}")
    if not sun2.PLAIN:
        for branch in ("f", "g"):
            merged = cluster.run(f"SELECT rowbranch.merge('{branch}');")
            if merged.error:
                differences.append(f"rowbranch.merge('{branch}') at the end: {merged.error}")
    for suffix in ("", "_items"):
        expected = cluster.ok(f"SELECT to_jsonb(r) FROM twin{suffix} r ORDER BY id;")
        actual = cluster.run(f"SELECT to_jsonb(r) FROM shop{suffix} r ORDER BY id;")
        if actual.error or actual.rows != expected:
            differences.append(f"rows of shop{suffix} on main after f and g were merged: expected {expected!r}, got {apps.outcome(actual)}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(AFTER_UPGRADE)} statements after pg_upgrade and the rows "
              "at the end (shop and shop_items are the enabled tables, with a branch f that had written before pg_upgrade; g is a branch made "
              "after it; both are merged before the last comparison): " + "; ".join(differences))


CHECKS = {
    "seen_column": check_seen_column,
    "user_schema": check_user_schema,
    "added_column_policy": check_added_column_policy,
    "inserted_in_with": check_inserted_in_with,
    "two_upserts": check_two_upserts,
    "row_type_functions": check_row_type_functions,
    "dropped_trigger_functions": check_dropped_trigger_functions,
    "own_row_updates": check_own_row_updates,
    "enum_key_cast": check_enum_key_cast,
    "hidden_after_wait": check_hidden_after_wait,
    "dollar_names": check_dollar_names,
    "pg_upgrade": check_pg_upgrade,
    "plain_side_race": check_plain_side_race,
    "replica_role": check_replica_role,
    "spilled_writes": check_spilled_writes,
}

if __name__ == "__main__":
    sys.exit(main())
