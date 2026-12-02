import importlib.util
import subprocess
import sys
import time
from pathlib import Path
from types import ModuleType

LIB = Path(__file__).resolve().parent


def load(name: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, LIB / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


w8b = load("rb_w8b")
w8 = w8b.w8
sun2 = w8b.sun2
last = w8b.last
rb = w8b.rb
apps = w8b.apps
shop = w8b.shop

DOUBLED = ("CREATE TABLE {t} (id int PRIMARY KEY, a int NOT NULL, b int NOT NULL, note text, "
           "s int GENERATED ALWAYS AS (a * 2) STORED UNIQUE, "
           "t int GENERATED ALWAYS AS (b + 1) STORED, CONSTRAINT {t}_t_key UNIQUE (t) DEFERRABLE);\n"
           "INSERT INTO {t} (id, a, b, note) SELECT k, k, k * 10, 'n' || k FROM generate_series(1, 6) k;\n")
GENERATED_UNIQUE = [
    ("f", "UPDATE {t} SET a = 2 WHERE id = 3;"),
    ("f", "UPDATE {t} SET a = 30 WHERE id = 3 RETURNING s;"),
    ("f", "INSERT INTO {t} (id, a, b) VALUES (7, 1, 70);"),
    ("f", "UPDATE {t} SET b = 20 WHERE id = 4;"),
    ("f", "INSERT INTO {t} (id, a, b) VALUES (6, 6, 600) ON CONFLICT (id) DO UPDATE SET a = 1;"),
    ("f", "BEGIN; SET CONSTRAINTS {t}_t_key DEFERRED; UPDATE {t} SET b = 20 WHERE id = 4; UPDATE {t} SET b = 21 WHERE id = 2; COMMIT; "
          "SELECT id, b, t FROM {t} WHERE id IN (2, 4) ORDER BY id;"),
    ("f", "BEGIN; SET CONSTRAINTS {t}_t_key DEFERRED; UPDATE {t} SET b = 10 WHERE id = 6; COMMIT;"),
    (None, "UPDATE {t} SET b = 10 WHERE id = 5;"),
    (None, "UPDATE {t} SET a = 1 WHERE id = 5;"),
    (None, "BEGIN; SET CONSTRAINTS ALL DEFERRED; UPDATE {t} SET b = 10 WHERE id = 5; COMMIT;"),
    (None, "UPDATE {t} SET b = 500, a = 50 WHERE id = 5 RETURNING s, t;"),
    (None, "UPDATE {t} SET note = 'kept' WHERE id = 1 RETURNING s, t;"),
]

RINGS = ("CREATE TABLE items{x} (id int PRIMARY KEY, c circle NOT NULL, area box, note text,"
         "CONSTRAINT items{x}_apart EXCLUDE USING gist (c WITH &&));\n")
RING_ROWS = ("INSERT INTO items{x} VALUES (1, '<(0,0),1>', '(1,1),(0,0)', 'a'), (2, '<(10,0),1>', '(11,1),(10,0)', 'b'), "
             "(3, '<(20,0),1>', '(21,1),(20,0)', 'c'), (4, '<(30,0),2>', NULL, 'd');\n")

TWO_KEYS = ("CREATE TABLE teams{x} (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);\n"
            "CREATE TABLE members{x} (id int PRIMARY KEY, team_id int REFERENCES teams{x} ON DELETE CASCADE, "
            "team_code int REFERENCES teams{x} (code), name text);\n"
            "CREATE TABLE badges{x} (id int PRIMARY KEY, member_id int REFERENCES members{x} ON DELETE CASCADE, "
            "team_id int REFERENCES teams{x}, label text);\n")
TWO_KEY_ROWS = ("INSERT INTO teams{x} SELECT k, k * 10, 'team' || k FROM generate_series(1, 6) k;\n"
                "INSERT INTO members{x} VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 40, 'c'), (40, 4, NULL, 'd'), (50, 5, 50, 'e'), "
                "(60, 6, 60, 'f');\n"
                "INSERT INTO badges{x} VALUES (300, 30, 4, 'z'), (500, 50, 5, 'w');\n")

BARE_KEYS = ("CREATE TABLE teams{x} (id int PRIMARY KEY, code int NOT NULL UNIQUE, name text);\n"
             "CREATE TABLE members{x} (id int PRIMARY KEY, team_id int, team_code int, name text);\n"
             "CREATE TABLE badges{x} (id int PRIMARY KEY, member_id int, team_id int, label text);\n")
LATE_KEYS = [
    "ALTER TABLE members{x} ADD CONSTRAINT members{x}_team_fk FOREIGN KEY (team_id) REFERENCES teams{x} ON DELETE CASCADE;",
    "ALTER TABLE members{x} ADD CONSTRAINT members{x}_code_fk FOREIGN KEY (team_code) REFERENCES teams{x} (code);",
    "ALTER TABLE badges{x} ADD CONSTRAINT badges{x}_member_fk FOREIGN KEY (member_id) REFERENCES members{x} ON DELETE CASCADE;",
    "ALTER TABLE badges{x} ADD CONSTRAINT badges{x}_team_fk FOREIGN KEY (team_id) REFERENCES teams{x};",
]

HELD = ("CREATE TABLE {t} (id int PRIMARY KEY, pos int NOT NULL, who text, "
        "CONSTRAINT {t}_pos_key UNIQUE (pos) DEFERRABLE INITIALLY DEFERRED);\n"
        "INSERT INTO {t} SELECT k, k, 'w' || k FROM generate_series(1, 8) k;\n"
        "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, note text, "
        "CONSTRAINT {t}_kids_fk FOREIGN KEY (pid) REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
        "INSERT INTO {t}_kids VALUES (10, 1, 'a'), (20, 2, 'b');\n"
        "CREATE TABLE {t}_slots (id int PRIMARY KEY, during int4range, "
        "CONSTRAINT {t}_slots_apart EXCLUDE USING gist (during WITH &&) DEFERRABLE INITIALLY DEFERRED);\n"
        "INSERT INTO {t}_slots VALUES (1, '[1,5)'), (2, '[10,20)');\n")
ORPHAN = "BEGIN; INSERT INTO {t}_kids VALUES (30, 999, 'late'); "
UNREFERENCED = "BEGIN; DELETE FROM {t} WHERE id = 2; "
TWICE = "BEGIN; UPDATE {t} SET pos = 2 WHERE id = 1; "
OVERLAP = "BEGIN; INSERT INTO {t}_slots VALUES (3, '[2,3)'); "
PENDING_ALTER = [
    (None, ORPHAN + "ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT;"),
    (None, ORPHAN + "ALTER TABLE {t}_kids ADD CONSTRAINT {t}_kids_note CHECK (note <> ''); COMMIT;"),
    (None, ORPHAN + "ALTER TABLE {t}_kids ALTER COLUMN note SET DEFAULT 'x'; COMMIT;"),
    (None, ORPHAN + "CREATE INDEX {t}_kids_note_idx ON {t}_kids (note); COMMIT;"),
    (None, ORPHAN + "ALTER TABLE {t} ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM {t}_kids;"),
    (None, UNREFERENCED + "ALTER TABLE {t} ADD COLUMN extra int; COMMIT;"),
    (None, UNREFERENCED + "ALTER TABLE {t}_kids ADD COLUMN extra int; ROLLBACK; SELECT count(*) FROM {t};"),
    (None, TWICE + "ALTER TABLE {t} ALTER COLUMN who SET NOT NULL; COMMIT;"),
    (None, TWICE + "ALTER TABLE {t} ADD COLUMN extra int; COMMIT;"),
    (None, OVERLAP + "ALTER TABLE {t}_slots ADD COLUMN extra int; COMMIT;"),
    ("f", "BEGIN; INSERT INTO {t}_kids VALUES (31, 998, 'late'); ALTER TABLE {t}_kids ADD COLUMN extra int; COMMIT;"),
    (None, ORPHAN + "TRUNCATE {t}_kids; COMMIT;"),
    (None, TWICE + "TRUNCATE {t}, {t}_kids; COMMIT;"),
    (None, OVERLAP + "TRUNCATE {t}_slots; COMMIT;"),
    (None, "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids), (SELECT count(*) FROM {t}_slots);"),
    (None, ORPHAN + "DROP TABLE {t}_kids; COMMIT;"),
    (None, OVERLAP + "DROP TABLE {t}_slots; COMMIT;"),
    (None, "SELECT count(*) FROM information_schema.columns WHERE table_name IN ('{t}', '{t}_kids', '{t}_slots') AND column_name = 'extra';"),
    (None, "SELECT (SELECT count(*) FROM {t}), (SELECT count(*) FROM {t}_kids), (SELECT count(*) FROM {t}_slots);"),
    ("f", "INSERT INTO {t}_kids VALUES (35, 5, 'f') RETURNING id;"),
]

LINKED_PAIR = ("CREATE TABLE {t} (id int PRIMARY KEY, pos int NOT NULL, who text);\n"
               "INSERT INTO {t} SELECT k, k, 'w' || k FROM generate_series(1, 8) k;\n"
               "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int, note text, "
               "CONSTRAINT {t}_kids_fk FOREIGN KEY (pid) REFERENCES {t} DEFERRABLE INITIALLY DEFERRED);\n"
               "INSERT INTO {t}_kids VALUES (10, 1, 'a'), (20, 2, 'b');\n")
TO_IMMEDIATE = "ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk DEFERRABLE INITIALLY IMMEDIATE; "
TO_DEFERRED = "ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk DEFERRABLE INITIALLY DEFERRED; "
REFERENCED_PENDING = [
    (None, "BEGIN; DELETE FROM {t} WHERE id = 2; " + TO_IMMEDIATE + "COMMIT;"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (29, 990, 'x'); INSERT INTO {t} VALUES (990, 990, 'p'); COMMIT; SELECT count(*) FROM {t}_kids;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 3; " + TO_IMMEDIATE + "COMMIT; SELECT 'changed';"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (30, 999, 'x'); INSERT INTO {t} VALUES (999, 999, 'p'); COMMIT;"),
    (None, "BEGIN; SET CONSTRAINTS {t}_kids_fk DEFERRED; DELETE FROM {t} WHERE id = 4; " + TO_DEFERRED + "COMMIT; SELECT 'changed';"),
    (None, "BEGIN; INSERT INTO {t}_kids VALUES (31, 998, 'x'); INSERT INTO {t} VALUES (998, 998, 'p'); COMMIT; SELECT count(*) FROM {t}_kids;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 1; " + TO_IMMEDIATE + "DELETE FROM {t}_kids WHERE id = 10; COMMIT; SELECT count(*) FROM {t};"),
    ("f", "BEGIN; SET CONSTRAINTS ALL DEFERRED; DELETE FROM {t} WHERE id = 2; " + TO_DEFERRED + "COMMIT;"),
    ("f", "BEGIN; INSERT INTO {t}_kids VALUES (32, 997, 'x'); INSERT INTO {t} VALUES (997, 997, 'p'); COMMIT;"),
    ("f", "INSERT INTO {t} VALUES (50, 50, 'f') RETURNING id;"),
]

APART = ("CREATE TABLE {t} (id int PRIMARY KEY, during int4range NOT NULL, tag text, "
         "CONSTRAINT {t}_apart EXCLUDE USING gist (during WITH &&), "
         "CONSTRAINT {t}_tag_once EXCLUDE (tag WITH =) WHERE (tag <> 'free'));\n"
         "INSERT INTO {t} VALUES (1, '[1,5)', 'a'), (2, '[10,20)', 'b'), (3, '[30,40)', 'free');\n")
CONFLICT_ON_EXCLUSION = [
    (None, "INSERT INTO {t} VALUES (4, '[3,4)', 'c') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (4, '[50,60)', 'c') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING;"),
    (None, "INSERT INTO {t} VALUES (5, '[70,80)', 'a') ON CONFLICT ON CONSTRAINT {t}_tag_once DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (5, '[70,80)', 'free') ON CONFLICT ON CONSTRAINT {t}_tag_once DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT {t}_apart DO UPDATE SET tag = 'y';"),
    (None, "INSERT INTO {t} VALUES (6, '[90,95)', 'x') ON CONFLICT ON CONSTRAINT {t}_nosuch DO NOTHING;"),
    ("f", "INSERT INTO {t} VALUES (7, '[12,13)', 'f') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (7, '[100,110)', 'f'), (8, '[105,120)', 'g') ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (9, '[130,140)', 'b') ON CONFLICT ON CONSTRAINT {t}_tag_once DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} SELECT 20 + k, int4range(k * 3, k * 3 + 2), 't' || k FROM generate_series(60, 63) k "
          "ON CONFLICT ON CONSTRAINT {t}_apart DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (10, '[200,210)', 'z') ON CONFLICT ON CONSTRAINT {t}_pkey DO NOTHING RETURNING id;"),
]

FULL_TOWNS = ("CREATE TABLE IF NOT EXISTS towns (id int, zone int, name text, PRIMARY KEY (id, zone));\n"
              "INSERT INTO towns SELECT k, 1, 't' || k FROM generate_series(1, 5) k ON CONFLICT DO NOTHING;\n"
              "CREATE TABLE members{x} (id int PRIMARY KEY, town_id int, zone int, name text NOT NULL, "
              "CONSTRAINT members{x}_town_fk FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL);\n")
FULL_TOWN_ROWS = "INSERT INTO members{x} VALUES (10, 1, 1, 'a'), (20, 2, 1, 'b'), (30, NULL, NULL, 'c');\n"

PLAIN_KEY_TYPE = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE bigint;"),
    (None, "INSERT INTO {t} VALUES (20, 5000000000, 1, 'big') RETURNING code;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 999, 'orphan');"),
    (None, "ALTER TABLE {t}_notes ALTER COLUMN ref TYPE bigint;"),
    (None, "INSERT INTO {t}_notes VALUES (3, 5000000000, 'n3') RETURNING id;"),
    (None, "DELETE FROM {t} WHERE id = 20;"),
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

PLAIN_KEY_DROP = [
    (None, "ALTER TABLE {t} ADD CONSTRAINT {t}_town_fk FOREIGN KEY (town_id) REFERENCES {t}_towns;"),
    (None, "ALTER TABLE {t} DROP COLUMN code;"),
    (None, "ALTER TABLE {t}_notes DROP COLUMN ref;"),
    (None, "DELETE FROM {t} WHERE code = 10 RETURNING id;"),
    (None, "ALTER TABLE {t}_notes ADD COLUMN ref int REFERENCES {t} (code);"),
    (None, "INSERT INTO {t}_notes VALUES (5, 'again', 999);"),
    (None, "INSERT INTO {t}_notes VALUES (5, 'again', 20) RETURNING id;"),
    (None, "ALTER TABLE {t} DROP COLUMN code CASCADE;"),
    (None, "INSERT INTO {t}_notes VALUES (6, 'no key any more', 12345) RETURNING id;"),
    (None, "ALTER TABLE {t}_towns DROP COLUMN id;"),
    (None, "ALTER TABLE {t} DROP COLUMN town_id;"),
    (None, "DELETE FROM {t}_towns WHERE id = 3 RETURNING id;"),
    ("f", "INSERT INTO {t} (id, val) VALUES (1001, 'f') RETURNING id;"),
    (None, "ALTER TABLE {t} ADD COLUMN town_id int REFERENCES {t}_towns;"),
    ("f", "INSERT INTO {t} (id, val, town_id) VALUES (1002, 'f', 99);"),
    (None, "ALTER TABLE {t}_towns DROP COLUMN id CASCADE;"),
    ("f", "INSERT INTO {t} (id, val, town_id) VALUES (1002, 'f', 99) RETURNING id;"),
    (None, "SELECT count(*) FROM {t}_towns;"),
    (None, "SELECT id, ref FROM {t}_notes ORDER BY id;"),
]

SPANS = ("CREATE TABLE items{x} (id int PRIMARY KEY, during int4range NOT NULL, spot point, note text, "
         "CONSTRAINT items{x}_apart EXCLUDE USING spgist (during WITH &&));\n")
SPAN_ROWS = "INSERT INTO items{x} VALUES (1, '[1,5)', '(1,1)', 'a'), (2, '[10,20)', '(2,2)', 'b'), (3, '[30,40)', '(3,3)', 'c');\n"

READ_BY_INDEX = ("CREATE TABLE {t} (id int PRIMARY KEY, qty int NOT NULL, price int NOT NULL, code text NOT NULL, kind int NOT NULL, "
                 "total int GENERATED ALWAYS AS (qty * price) STORED);\n"
                 "CREATE UNIQUE INDEX {t}_code_low ON {t} (lower(code));\n"
                 "CREATE UNIQUE INDEX {t}_kind_once ON {t} (price) WHERE kind > 0;\n"
                 "INSERT INTO {t} (id, qty, price, code, kind) SELECT k, k, k * 100, 'C' || k, k % 2 FROM generate_series(1, 6) k;\n")
INDEX_COLUMN_TYPE = [
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE varchar(20);"),
    (None, "INSERT INTO {t} (id, qty, price, code, kind) VALUES (7, 7, 7000, 'c1', 0);"),
    ("f", "INSERT INTO {t} (id, qty, price, code, kind) VALUES (1001, 1, 10010, 'c2', 0);"),
    (None, "ALTER TABLE {t} ALTER COLUMN kind TYPE bigint;"),
    ("f", "INSERT INTO {t} (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 5000000000);"),
    ("f", "INSERT INTO {t} (id, qty, price, code, kind) VALUES (1001, 1, 100, 'f1', 0) RETURNING pg_typeof(kind), pg_typeof(code);"),
    (None, "ALTER TABLE {t} ALTER COLUMN total TYPE bigint;"),
    (None, "ALTER TABLE {t} ALTER COLUMN qty TYPE bigint;"),
    (None, "INSERT INTO {t} (id, qty, price, code, kind) VALUES (8, 8, 800, 'c8', 0) RETURNING total, pg_typeof(total);"),
    (None, "INSERT INTO {t} (id, qty, price, code, kind) VALUES (9, 9, 300, 'c9', 7);"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE int USING length(code);"),
    (None, "INSERT INTO {t} (id, qty, price, code, kind) VALUES (9, 9, 900, 'C8', 0);"),
    (None, "INSERT INTO {t} (id, qty, price, code, kind) VALUES (9, 9, 900, 'c9', 0) RETURNING id;"),
]

TWO_AT_ONCE = "'A@x.org'"
PARALLEL_COPIES = 6
PARALLEL_JOBS = ["-j", "6"]
PARALLEL_TOLERANT = False

COST_ROWS = 8000
COST_LIMIT = 10.0
COST_DEFERRABLE = ""


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w8c.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_generated_unique(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", DOUBLED, [""], GENERATED_UNIQUE, 7,
                   "statements that write the columns from which stored generated columns under unique constraints are computed")


def check_same_under_equals(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], RINGS, RING_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "UPDATE items{x} SET c = '<(10,0),1>' WHERE id = 1;")
    family.write("f", "UPDATE items{x} SET c = '<(10.5,0),1>' WHERE id = 3;")
    family.write("f", "UPDATE items{x} SET c = '<(50,0),1>' WHERE id = 1 RETURNING id;")
    family.write("f", "UPDATE items{x} SET c = '<(31,0),1>' WHERE id = 3;")
    family.write("g", "UPDATE items{x} SET c = '<(20,0),2>' WHERE id = 4;")
    family.write("g", "UPDATE items{x} SET c = '<(40,0),2>', note = 'moved' WHERE id = 4 RETURNING id;")
    family.write("main", "UPDATE items{x} SET c = '<(10,0),1>' WHERE id = 1;")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_boxes EXCLUDE USING gist (area WITH &&);")
    family.write("f", "UPDATE items{x} SET area = '(11,1),(10,0)' WHERE id = 3;")
    family.write("g", "UPDATE items{x} SET area = '(21.5,1),(20.5,0)' WHERE id = 1;")
    family.write("g", "UPDATE items{x} SET area = '(101,1),(100,0)' WHERE id = 1 RETURNING id;")
    family.write("main", "UPDATE items{x} SET area = '(10.5,1),(9.5,0)' WHERE id = 1;")
    family.compare("after updates that move a circle or a box onto another row's without changing its size")
    family.branch("k", "f")
    family.write("k", "UPDATE items{x} SET c = '<(20,0),1>' WHERE id = 1;")
    family.write("k", "UPDATE items{x} SET c = '<(60,0),1>' WHERE id = 1 RETURNING id;")
    family.branch("m")
    family.write("m", "UPDATE items{x} SET c = '<(20.5,0),1>' WHERE id = 2;")
    family.write("m", "INSERT INTO items{x} VALUES (9, '<(70,0),1>', NULL, 'm') RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("updates under exclusion constraints on a circle and on a box, whose = operator compares areas")


def check_cascade_beside(cluster: "rb.Cluster") -> None:
    cascade_beside(cluster, TWO_KEYS, [])


def check_cascade_beside_late(cluster: "rb.Cluster") -> None:
    cascade_beside(cluster, BARE_KEYS, LATE_KEYS)


def cascade_beside(cluster: "rb.Cluster", schema: str, later: list[str]) -> None:
    family = last.Family(cluster, ["teams", "members", "badges"], schema, TWO_KEY_ROWS)
    family.branch("f")
    for statement in later:
        family.ddl(statement)
    family.branch("g")
    family.write("f", "DELETE FROM teams{x} WHERE id = 1 RETURNING id;")
    family.write("f", "SELECT (SELECT count(*) FROM members{x}), (SELECT count(*) FROM badges{x});")
    family.write("g", "DELETE FROM teams{x} WHERE id = 3 RETURNING id;")
    family.write("main", "DELETE FROM teams{x} WHERE id = 4;")
    family.write("main", "DELETE FROM teams{x} WHERE id = 2 RETURNING id;")
    family.write("f", "UPDATE teams{x} SET code = 55 WHERE id = 5;")
    family.write("main", "DELETE FROM teams{x} WHERE id = 6 RETURNING id;")
    family.write("g", "DELETE FROM teams{x} WHERE id = 4 RETURNING id;")
    family.write("g", "DELETE FROM members{x} WHERE id = 50 RETURNING id;")
    family.write("g", "DELETE FROM teams{x} WHERE id IN (5, 6) RETURNING id;")
    family.write("g", "SELECT (SELECT count(*) FROM teams{x}), (SELECT count(*) FROM members{x}), (SELECT count(*) FROM badges{x});")
    family.compare("after deletes of rows that one key removes by ON DELETE CASCADE while a second key without an action references them too")
    family.branch("k", "f")
    family.write("k", "DELETE FROM teams{x} WHERE id = 2 RETURNING id;")
    family.write("k", "DELETE FROM teams{x} WHERE id = 4;")
    family.branch("m")
    family.write("m", "INSERT INTO teams{x} VALUES (7, 70, 'm'), (8, 80, 'kept');")
    family.write("m", "INSERT INTO members{x} VALUES (70, 7, 70, 'm') RETURNING id;")
    family.write("m", "DELETE FROM teams{x} WHERE id = 7 RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from f and a branch made from main at the end, the second merged")
    family.finish("deletes through an ON DELETE CASCADE key beside a second key of the same rows that has no action")


def check_pending_alter(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", HELD, ["", "_kids", "_slots"], PENDING_ALTER, 2,
                   "transactions that run ALTER TABLE, CREATE INDEX, TRUNCATE or DROP TABLE on a table while a deferred check of that table is pending")


def check_referenced_pending(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", LINKED_PAIR, ["", "_kids"], REFERENCED_PENDING, 3,
                   "transactions that change a foreign key between INITIALLY DEFERRED and INITIALLY IMMEDIATE while a check of its referenced side is pending")


def check_conflict_on_exclusion(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", APART, [""], CONFLICT_ON_EXCLUSION, 4,
                   "INSERT ... ON CONFLICT ON CONSTRAINT statements that name an exclusion constraint")


def check_match_full_plain(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["members"], FULL_TOWNS, FULL_TOWN_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO members{x} VALUES (40, 3, NULL, 'half');")
    family.write("f", "INSERT INTO members{x} VALUES (40, NULL, NULL, 'none') RETURNING id;")
    family.write("f", "INSERT INTO members{x} VALUES (41, 3, 1, 'full') RETURNING id;")
    family.write("f", "INSERT INTO members{x} VALUES (42, 9, 1, 'orphan');")
    family.write("g", "UPDATE members{x} SET zone = NULL WHERE id = 10;")
    family.write("g", "UPDATE members{x} SET name = 'renamed' WHERE id = 10 RETURNING id;")
    family.write("g", "DELETE FROM members{x} WHERE id = 20 RETURNING id;")
    family.write("main", "UPDATE members{x} SET town_id = NULL, zone = NULL WHERE id = 20 RETURNING id;")
    family.ddl("ALTER TABLE members{x} DROP CONSTRAINT members{x}_town_fk;")
    family.write("main", "INSERT INTO members{x} VALUES (50, 9, NULL, 'half and unknown') RETURNING id;")
    late = "ALTER TABLE members{x} ADD CONSTRAINT members{x}_town_late FOREIGN KEY (town_id, zone) REFERENCES towns MATCH FULL;"
    family.ddl(late)
    family.write("main", "DELETE FROM members{x} WHERE id = 50 RETURNING id;")
    family.ddl(late)
    family.write("f", "INSERT INTO members{x} VALUES (43, 2, NULL, 'half');")
    family.write("f", "INSERT INTO members{x} VALUES (43, 2, 1, 'full') RETURNING id;")
    family.write("f", "INSERT INTO members{x} VALUES (44, 8, 1, 'orphan');")
    family.write("g", "UPDATE members{x} SET town_id = NULL WHERE id = 10;")
    family.write("g", "UPDATE members{x} SET town_id = NULL, zone = NULL WHERE id = 10 RETURNING id;")
    family.compare("after writes under a MATCH FULL foreign key to a plain table, made before enable(), and one added after it")
    family.branch("m")
    family.write("m", "INSERT INTO members{x} VALUES (45, 4, 7, 'unknown zone');")
    family.write("m", "INSERT INTO members{x} VALUES (45, 4, 1, 'm') RETURNING id;")
    family.merge("m")
    family.compare("after a branch made from main at the end was merged")
    family.finish("MATCH FULL foreign keys from an enabled table to a plain table")


def check_plain_key_type(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8b.MIXED, [""], PLAIN_KEY_TYPE, 3,
                   "statements that change the type of the columns of foreign keys between an enabled table and plain tables, and writes against those keys")


def check_plain_key_drop(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w8b.MIXED, [""], PLAIN_KEY_DROP, 3,
                   "statements that drop the columns of foreign keys between an enabled table and plain tables, and writes afterwards")


def check_spgist_exclusion(cluster: "rb.Cluster") -> None:
    family = last.Family(cluster, ["items"], SPANS, SPAN_ROWS)
    family.branch("f")
    family.branch("g")
    family.write("f", "INSERT INTO items{x} VALUES (4, '[12,14)', '(4,4)', 'd');")
    family.write("f", "INSERT INTO items{x} VALUES (4, '[50,60)', '(4,4)', 'd') RETURNING id;")
    family.write("g", "UPDATE items{x} SET during = '[3,8)' WHERE id = 2;")
    family.write("g", "DELETE FROM items{x} WHERE id = 1 RETURNING id;")
    family.write("g", "UPDATE items{x} SET during = '[3,8)' WHERE id = 2 RETURNING id;")
    family.write("main", "INSERT INTO items{x} VALUES (5, '[35,36)', '(5,5)', 'e');")
    family.ddl("ALTER TABLE items{x} ADD CONSTRAINT items{x}_spot EXCLUDE USING spgist (spot WITH ~=);")
    family.write("f", "INSERT INTO items{x} VALUES (6, '[70,71)', '(2,2)', 'x');")
    family.write("f", "INSERT INTO items{x} VALUES (6, '[70,71)', '(6,6)', 'x') RETURNING id;")
    family.write("main", "UPDATE items{x} SET spot = '(1,1)' WHERE id = 3;")
    family.write("main", "UPDATE items{x} SET spot = '(9,9)' WHERE id = 3 RETURNING id;")
    family.compare("after writes under exclusion constraints USING spgist, one made before enable() and one after")
    family.ddl("ALTER TABLE items{x} DROP CONSTRAINT items{x}_apart;")
    family.write("f", "INSERT INTO items{x} VALUES (7, '[2,3)', '(7,7)', 'z') RETURNING id;")
    family.branch("k", "g")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[80,81)', '(3,3)', 'k');")
    family.write("k", "INSERT INTO items{x} VALUES (10, '[80,81)', '(10,10)', 'k') RETURNING id;")
    family.branch("m")
    family.write("m", "INSERT INTO items{x} VALUES (11, '[90,91)', '(11,11)', 'm') RETURNING id;")
    family.merge("m")
    family.compare("after one constraint was dropped, a branch was made from g and a branch made from main at the end was merged")
    family.finish("exclusion constraints USING spgist, one the table had before enable() and one added after it")


def check_index_column_type(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", READ_BY_INDEX, [""], INDEX_COLUMN_TYPE, 3,
                   "statements that change the type of a column an expression or the WHERE of a unique index reads, or of a generated column")


def timed(cluster: "rb.Cluster", sql: str, branch: str | None) -> float:
    started = time.monotonic()
    cluster.ok(sql, branch)
    return time.monotonic() - started


def check_exclusion_cost(cluster: "rb.Cluster") -> None:
    rows = COST_ROWS
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\nCREATE EXTENSION pg_rowbranch;\n")
    for table in ("spans", "plain_spans"):
        cluster.ok(f"CREATE TABLE {table} (id int PRIMARY KEY, r int4range NOT NULL, note text, "
                   f"CONSTRAINT {table}_apart EXCLUDE USING gist (r WITH &&){COST_DEFERRABLE});\n"
                   f"INSERT INTO {table} SELECT k, int4range(k * 10, k * 10 + 5), 'main' FROM generate_series(1, {2 * rows}) k;\n")
    cluster.ok("SELECT rowbranch.enable('spans');\nSELECT rowbranch.create_branch('g');\nSELECT rowbranch.create_branch('h');\n")
    problems: list[str] = []
    figures: list[str] = []
    for state, branch, first in (("without statistics", "g", 2 * rows), ("after ANALYZE", "h", 2 * rows)):
        if state == "after ANALYZE":
            cluster.ok("DELETE FROM plain_spans WHERE note = 'branch';\nANALYZE spans;\nANALYZE plain_spans;\n")
        insert = ("INSERT INTO {table} SELECT k, int4range(k * 10, k * 10 + 5), 'branch' "
                  f"FROM generate_series({first + 1}, {first + rows}) k;")
        plain = timed(cluster, insert.format(table="plain_spans"), None)
        enabled = timed(cluster, insert.format(table="spans"), branch)
        ratio = enabled / plain
        figures.append(f"{state}: {enabled * 1000:.0f} ms on branch {branch} against {plain * 1000:.0f} ms on a plain table, {ratio:.1f} times")
        if ratio > COST_LIMIT:
            rb.time_problem(problems, f"{state}, an INSERT of {rows} rows on branch {branch}, which inherits {2 * rows} rows, took {enabled * 1000:.0f} ms, "
                            f"{ratio:.1f} times the {plain * 1000:.0f} ms of the same INSERT into a plain table that holds {2 * rows} rows "
                            f"(limit {COST_LIMIT:.0f} times)")
        inherited = cluster.run("INSERT INTO spans VALUES (9000001, '[12,13)', 'x');", branch)
        own = cluster.run(f"INSERT INTO spans VALUES (9000002, int4range({(first + 5) * 10 + 1}, {(first + 5) * 10 + 2}), 'x');", branch)
        batch = cluster.run(f"INSERT INTO spans SELECT 9000010 + k, int4range({(first + rows) * 10 + 100} + k * 10, {(first + rows) * 10 + 105} + k * 10), 'x' "
                            f"FROM generate_series(1, 50) k UNION ALL SELECT 9000099, int4range({rows * 10 + 1}, {rows * 10 + 2}), 'x';", branch)
        free = cluster.run("INSERT INTO spans VALUES (9000003, '[6,8)', 'x') RETURNING id;", branch)
        for what, got, wanted in (("a row that overlaps an inherited row", inherited.error, "23P01"),
                                  ("a row that overlaps a row the branch inserted", own.error, "23P01"),
                                  ("51 rows of which the last overlaps an inherited row", batch.error, "23P01"),
                                  ("a row that overlaps nothing", free.error, None)):
            if got != wanted:
                problems.append(f"{state}, on branch {branch} an INSERT of {what} gave {got or 'no error'}, expected {wanted or 'no error'}")
        count = cluster.ok("SELECT count(*) FROM spans;", branch)
        if count != [[str(3 * rows + 1)]]:
            problems.append(f"{state}, branch {branch} holds {count[0][0]} rows, expected {3 * rows + 1}")
    print("exclusion_cost: " + "; ".join(figures))
    rb.expect(not problems, f"{len(problems)} problems with INSERT on a branch under an exclusion constraint: " + "; ".join(problems))


def check_parallel_restore(cluster: "rb.Cluster") -> None:
    cluster.ok(shop.SHOP)
    rb.expect_equal(cluster.ok("SELECT count(*) FROM rowbranch.enabled;"), [["3"]], "enabled tables")
    cluster.ok(shop.SHOP_LATER)
    cluster.ok(w8b.ROUND)
    archive = str(cluster.root / "parallel.dump")
    cluster.tool("pg_dump", "-Fc", "-f", archive)
    copies = [f"copy_{number}" for number in range(1, PARALLEL_COPIES + 1)]
    failed: list[str] = []
    for name in list(copies):
        cluster.tool("createdb", name)
        restored = subprocess.run(["pg_restore", "--exit-on-error", *PARALLEL_JOBS, "-d", name, archive],
                                  env=cluster.env, capture_output=True, text=True, timeout=600)
        if restored.returncode != 0:
            failed.append(f"{name}: {restored.stderr.strip()[-400:]}")
            if PARALLEL_TOLERANT:
                copies.remove(name)
    if PARALLEL_TOLERANT:
        print(f"parallel_restore: {len(failed)} restores failed and are left out, {len(copies)} compared", flush=True)
    else:
        rb.expect(not failed, f"{len(failed)} of {len(copies)} runs of pg_restore -j 6 of one custom-format dump, each into a new database, "
                  "failed: " + " | ".join(failed))
    differences: list[str] = []
    statements = [(branch, statement) for branch, statement in w8b.ROUND_STATEMENTS if TWO_AT_ONCE not in statement]
    rb.expect_equal(len(statements), len(w8b.ROUND_STATEMENTS) - 1, "statements compared after the restores")
    for branch, statement in statements:
        original = cluster.run(statement, branch)
        for name in copies:
            cluster.env["PGDATABASE"] = name
            try:
                copied = cluster.run(statement, branch)
            finally:
                cluster.env["PGDATABASE"] = "postgres"
            if (original.error, sorted(original.rows)) != (copied.error, sorted(copied.rows)):
                differences.append(f"`{statement}` on {branch or 'main'} in {name}: "
                                   f"the original gives {apps.outcome(original)}, the copy {apps.outcome(copied)}")
    rb.expect(not differences, f"{len(differences)} of {len(copies) * len(statements)} statements give something else in a database restored "
              "with pg_restore -j 6 than in the one that was dumped: " + "; ".join(differences))


CHECKS = {
    "generated_unique": check_generated_unique,
    "same_under_equals": check_same_under_equals,
    "cascade_beside": check_cascade_beside,
    "cascade_beside_late": check_cascade_beside_late,
    "pending_alter": check_pending_alter,
    "referenced_pending": check_referenced_pending,
    "conflict_on_exclusion": check_conflict_on_exclusion,
    "match_full_plain": check_match_full_plain,
    "plain_key_type": check_plain_key_type,
    "plain_key_drop": check_plain_key_drop,
    "spgist_exclusion": check_spgist_exclusion,
    "index_column_type": check_index_column_type,
    "exclusion_cost": check_exclusion_cost,
    "parallel_restore": check_parallel_restore,
}

if __name__ == "__main__":
    sys.exit(main())
