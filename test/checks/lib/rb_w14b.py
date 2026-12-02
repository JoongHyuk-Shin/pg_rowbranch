import importlib.util
import sys
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w8c = load("rb_w8c")
w8b = w8c.w8b
sun2 = w8c.sun2
rb = w8c.rb

PLAIN_KEY_TYPE = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE bigint;"),
    (None, "INSERT INTO {t} VALUES (20, 5000000000, 1, 'big') RETURNING code;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    (None, "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE bigint;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 30, 'n3') RETURNING id, pg_typeof(ref);"),
    (None, "DELETE FROM {t} WHERE id = 3;"),
    ("f", "DELETE FROM {t} WHERE code = 20;"),
    (None, "ALTER TABLE {t} ALTER COLUMN town_id TYPE bigint;"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 99, 'f');"),
    ("f", "INSERT INTO {t} VALUES (1001, 10010, 2, 'f') RETURNING pg_typeof(town_id);"),
    (None, "ALTER TABLE {t}_towns ALTER COLUMN id TYPE bigint;"),
    (None, "DELETE FROM {t}_towns WHERE id = 3;"),
    (None, "ALTER TABLE {t} ALTER COLUMN town_id TYPE text;"),
    (None, "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE text USING ref::text;"),
    (None, "INSERT INTO {t} VALUES (21, 210, 98, 'x');"),
    (None, "INSERT INTO {t} VALUES (21, 210, 4, 'x') RETURNING pg_typeof(code), pg_typeof(town_id);"),
    (None, "SELECT id, ref, pg_typeof(ref) FROM {t}_notes ORDER BY id;"),
]

LOGGED = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
          "INSERT INTO {t} SELECT k, 'n' || k FROM generate_series(1, 9) k;\n"
          "CREATE TABLE {t}_log (seq serial PRIMARY KEY, line text);\n"
          "CREATE FUNCTION {t}_before() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "INSERT INTO {t}_log (line) VALUES ('before ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); "
          "IF TG_OP = 'DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;\n"
          "CREATE FUNCTION {t}_after() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "INSERT INTO {t}_log (line) VALUES (TG_NAME || ' ' || TG_OP || ' ' || coalesce(OLD.id::text, '-') || ' ' || coalesce(NEW.id::text, '-')); "
          "RETURN NULL; END $$;\n"
          "CREATE TRIGGER {t}_b BEFORE INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_before();\n"
          "CREATE TRIGGER {t}_a AFTER INSERT OR UPDATE OR DELETE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();\n"
          "CREATE TRIGGER {t}_k AFTER UPDATE OF id ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_after();\n")
LOGGED_MORE = ""
LOG = " SELECT line FROM {t}_log ORDER BY seq;"
KEY_UPDATE_TRIGGERS = [
    (None, "DELETE FROM {t}_log; UPDATE {t} SET id = 70 WHERE id = 7 RETURNING id;" + LOG),
    (None, "DELETE FROM {t}_log; UPDATE {t} SET id = 71, note = 'moved' WHERE id = 1 RETURNING id, note;" + LOG),
    ("f", "DELETE FROM {t}_log; UPDATE {t} SET id = 80 WHERE id = 8 RETURNING id;" + LOG),
    ("f", "DELETE FROM {t}_log; UPDATE {t} SET id = id + 0 WHERE id = 9;" + LOG),
    (None, "DELETE FROM {t}_log; UPDATE {t} SET note = 'plain' WHERE id = 2;" + LOG),
    ("f", "DELETE FROM {t}_log; INSERT INTO {t} VALUES (1001, 'f'); DELETE FROM {t} WHERE id = 3;" + LOG),
    (None, "DELETE FROM {t}_log; UPDATE {t} SET id = 72 WHERE id = 70;" + LOG),
    (None, "DELETE FROM {t}_log; UPDATE {t} SET id = 5 WHERE id = 4;" + LOG),
]

MOVING = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text);\n"
          "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n"
          "CREATE TABLE {t}_kids (id int PRIMARY KEY, pcode int REFERENCES {t} (code), note text);\n"
          "INSERT INTO {t}_kids VALUES (10, 10, 'a'), (20, 20, 'b'), (30, 30, 'c');\n"
          "CREATE FUNCTION {t}_move() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN "
          "IF NEW.note LIKE 'move%' AND NEW.note IS DISTINCT FROM OLD.note THEN NEW.code := OLD.code + 500; END IF; RETURN NEW; END $$;\n"
          "CREATE TRIGGER {t}_move BEFORE UPDATE ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_move();\n")
MOVED_CODES = [
    (None, "UPDATE {t} SET note = 'move' WHERE id = 1;"),
    ("f", "UPDATE {t} SET note = 'move' WHERE id = 2;"),
    (None, "UPDATE {t} SET note = 'move' WHERE id = 5 RETURNING code;"),
    ("f", "UPDATE {t} SET note = 'move' WHERE id = 6 RETURNING code;"),
    ("f", "INSERT INTO {t}_kids VALUES (1001, 560, 'f') RETURNING id;"),
    ("f", "UPDATE {t} SET note = 'move again' WHERE id = 6;"),
    (None, "UPDATE {t} SET note = 'still' WHERE id = 3 RETURNING code;"),
    (None, "INSERT INTO {t} VALUES (9, 90, 'new'); UPDATE {t} SET note = 'move' WHERE id = 9 RETURNING code;"),
    (None, "DELETE FROM {t}_kids WHERE id = 30 RETURNING id; UPDATE {t} SET note = 'move' WHERE id = 3 RETURNING code;"),
    (None, "UPDATE {t} SET note = 'move on' WHERE id IN (1, 4);"),
]

CODED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text);\n"
         "INSERT INTO {t} VALUES (1, 10, 'a'), (2, 20, 'b'), (3, 30, 'c');\n")
SAME_TYPE_USING = [
    ("f", "INSERT INTO {t} VALUES (100, 1000, 'f') RETURNING id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE int USING CASE code WHEN 1000 THEN 10 ELSE code END;"),
    ("f", "SELECT id, code FROM {t} ORDER BY id;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE int USING code + 1;"),
    ("f", "INSERT INTO {t} VALUES (101, 1001, 'dup');"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE bigint USING CASE code WHEN 1001 THEN 11 ELSE code END;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE int USING CASE code WHEN 31 THEN 21 ELSE code END;"),
    ("f", "SELECT id, code, pg_typeof(code) FROM {t} ORDER BY id;"),
]

VIEWED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int, tag text, CONSTRAINT {t}_code UNIQUE (code));\n"
          "INSERT INTO {t} SELECT k, k * 10, 't' || k FROM generate_series(1, 5) k;\n")
VIEW_UPSERT_SOURCES = [
    (None, "CREATE VIEW {t}_v AS SELECT * FROM {t};"),
    (None, "INSERT INTO {t}_v (id, code) VALUES (20, (SELECT 200)) ON CONFLICT DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t}_v (id, code) VALUES (1, (SELECT 999)) ON CONFLICT (id) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t}_v (id, code, tag) VALUES (2, 21, (SELECT 'sub')) ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, code, tag;"),
    (None, "WITH src AS (SELECT 21 AS id, 210 AS code) INSERT INTO {t}_v (id, code) SELECT id, code FROM src ON CONFLICT (code) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t}_v (id, code) WITH src AS (SELECT 22 AS id, 30 AS code) SELECT id, code FROM src "
           "ON CONFLICT (code) DO UPDATE SET tag = 'with' RETURNING id, code, tag;"),
    ("f", "INSERT INTO {t}_v (id, code) VALUES (1001, (SELECT 10010)) ON CONFLICT DO NOTHING RETURNING id;"),
    ("f", "WITH src AS (SELECT 4 AS id, 40 AS code) INSERT INTO {t}_v (id, code, tag) SELECT id, code, 'f' FROM src "
          "ON CONFLICT (id) DO UPDATE SET tag = excluded.tag RETURNING id, tag;"),
    ("f", "INSERT INTO {t}_v (id, code) SELECT id + 2000, code + 20000 FROM {t} WHERE id IN (SELECT 5) ON CONFLICT (code) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t}_v (id, code) VALUES (23, 230) ON CONFLICT DO NOTHING RETURNING id;"),
]

CASTERS = ("CREATE ROLE keeper;\nCREATE ROLE guest;\nGRANT CREATE, USAGE ON SCHEMA public TO keeper, guest;\n"
           "CREATE TABLE seen (n serial PRIMARY KEY, who text);\nGRANT ALL ON seen, seen_n_seq TO PUBLIC;\n"
           "SET ROLE guest;\nCREATE TYPE mark AS ENUM ('10', '20', '30', '40', '999');\n"
           "CREATE FUNCTION mark_to_int(m mark) RETURNS int LANGUAGE plpgsql AS $$ BEGIN "
           "INSERT INTO public.seen (who) VALUES (current_user); RETURN (m::text)::int; END $$;\n"
           "CREATE CAST (mark AS int) WITH FUNCTION mark_to_int(mark) AS IMPLICIT;\nRESET ROLE;\n")
CAST_KEY = ("CREATE TABLE {t} (id int PRIMARY KEY, code int NOT NULL UNIQUE, note text);\n"
            "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 5) k;\n"
            "ALTER TABLE {t} OWNER TO keeper;\nGRANT SELECT, REFERENCES ON {t} TO guest;\n"
            "CREATE TABLE {t}_notes (id int PRIMARY KEY, ref mark, body text);\n"
            "INSERT INTO {t}_notes VALUES (1, '10', 'a'), (2, '20', 'b');\n"
            "ALTER TABLE {t}_notes OWNER TO guest;\n")
WHO = " SELECT DISTINCT who FROM seen ORDER BY who;"
GUEST = "SET ROLE guest; DELETE FROM seen; "
KEEPER = "SET ROLE keeper; DELETE FROM seen; "
CAST_KEY_ADDED = [
    (None, GUEST + "ALTER TABLE {t}_notes ADD CONSTRAINT {t}_notes_fk FOREIGN KEY (ref) REFERENCES {t} (code);" + WHO),
    (None, "SET ROLE guest; INSERT INTO {t}_notes VALUES (3, '30', 'c') RETURNING id;"),
    (None, "SET ROLE guest; INSERT INTO {t}_notes VALUES (4, '999', 'orphan');"),
    ("f", "SET ROLE guest; INSERT INTO {t}_notes VALUES (5, '20', 'f') RETURNING id;"),
    (None, "SET ROLE keeper; DELETE FROM {t} WHERE id = 1;"),
    (None, "SET ROLE guest; UPDATE {t}_notes SET ref = '40' WHERE id = 1 RETURNING id;"),
]
CAST_KEY_REFERENCED = CAST_KEY_ADDED + [
    (None, KEEPER + "DELETE FROM {t} WHERE id = 5 RETURNING id;" + WHO),
    ("f", KEEPER + "UPDATE {t} SET code = 15 WHERE id = 1 RETURNING id;" + WHO),
    (None, KEEPER + "UPDATE {t} SET code = 45 WHERE id = 4;" + WHO),
]


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w14b.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_plain_key_type(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8b.MIXED, [""], PLAIN_KEY_TYPE, 3,
                   "statements that change the type of the columns of foreign keys between an enabled table and plain tables, and writes against those keys")


def check_key_update_triggers(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", LOGGED + LOGGED_MORE, [""], KEY_UPDATE_TRIGGERS, 3,
                   "statements on a table with row triggers that log what fired, most of them an UPDATE of the primary key")


def check_moved_codes(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", MOVING, ["", "_kids"], MOVED_CODES, 4,
                   "statements on a referenced table whose BEFORE UPDATE row trigger assigns the referenced unique column")


def check_same_type_using(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", CODED, [""], SAME_TYPE_USING, 4,
                   "statements, most of them ALTER COLUMN ... TYPE ... USING on a unique column")


def check_view_upsert_sources(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", VIEWED, [""], VIEW_UPSERT_SOURCES, 3,
                   "statements, most of them INSERT ... ON CONFLICT through a view with a subquery or a WITH in the statement")


def check_cast_key_added(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, CASTERS, CAST_KEY, [""], CAST_KEY_ADDED, 1,
                   "statements on a foreign key from a plain table whose comparison calls the role's own cast function; ADD CONSTRAINT also returns the roles that function ran as")


def check_cast_key_referenced(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, CASTERS, CAST_KEY, [""], CAST_KEY_REFERENCED, 2,
                   "statements on a foreign key from a plain table whose comparison calls the role's own cast function; "
                   "ADD CONSTRAINT and the writes of the referenced table also return the roles that function ran as")


CHECKS = {
    "plain_key_type": check_plain_key_type,
    "key_update_triggers": check_key_update_triggers,
    "moved_codes": check_moved_codes,
    "same_type_using": check_same_type_using,
    "view_upsert_sources": check_view_upsert_sources,
    "cast_key_added": check_cast_key_added,
    "cast_key_referenced": check_cast_key_referenced,
}

if __name__ == "__main__":
    sys.exit(main())
