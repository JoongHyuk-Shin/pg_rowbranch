import importlib.util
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


w13 = load("rb_w13")
sun2 = w13.sun2
last = w13.last
rb = w13.rb
apps = w13.apps
nxt = w13.nxt

RETYPED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text);\n"
           "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n"
           "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, "
           "pcode int REFERENCES {t} (code) DEFERRABLE INITIALLY DEFERRED, note text);\n"
           "INSERT INTO {t}_kids VALUES (10, 1, 10, 'a'), (20, 2, 20, 'b'), (30, 3, 30, 'c');\n")
LOST = ("SELECT (SELECT count(*) FROM {t}_kids k WHERE NOT EXISTS (SELECT 1 FROM {t} p WHERE p.id = k.pid)), "
        "(SELECT count(*) FROM {t}_kids k WHERE NOT EXISTS (SELECT 1 FROM {t} p WHERE p.code = k.pcode));")
KIDS = "SELECT id, pid, pcode FROM {t}_kids ORDER BY id;"
RETYPED_KEY_ROWS = [
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pid TYPE int USING pid + 1000;"),
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pid TYPE bigint USING pid + 1000;"),
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pcode TYPE int USING pcode + 1000;"),
    (None, "ALTER TABLE {t} ALTER COLUMN id TYPE int USING id + 1000;"),
    (None, "ALTER TABLE {t} ALTER COLUMN code TYPE bigint USING code + 1000;"),
    (None, LOST),
    (None, KIDS),
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pid TYPE int USING pid + 1;"),
    (None, KIDS),
    ("f", "INSERT INTO {t}_kids VALUES (40, 8, 70, 'f') RETURNING id;"),
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pid TYPE int USING CASE WHEN pid = 8 THEN 1008 ELSE pid END;"),
    (None, "ALTER TABLE {t}_kids ALTER COLUMN pcode TYPE bigint USING pcode + 10;"),
    ("f", "SELECT id, pid, pcode FROM {t}_kids WHERE id IN (10, 40) ORDER BY id;"),
    (None, "SELECT string_agg(column_name || ' ' || data_type, ', ' ORDER BY ordinal_position) FROM information_schema.columns "
           "WHERE table_name = '{t}_kids';"),
    (None, "DELETE FROM {t} WHERE id = 4;"),
    (None, "DELETE FROM {t} WHERE id = 1 RETURNING id;"),
    (None, LOST),
]

PARENTS = ("CREATE TABLE {t} (id int PRIMARY KEY, note text);\n"
           "INSERT INTO {t} SELECT k * 100 + n * 10 + d, 'p' FROM generate_series(7, 8) k, generate_series(0, 5) n, (VALUES (0), (5), (6)) v(d);\n"
           "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, note text);\n"
           "INSERT INTO {t}_kids SELECT k * 100 + n * 10 + 1, k * 100 + n * 10, 'pre' FROM generate_series(7, 8) k, generate_series(0, 5) n;\n")
WAITING_PAIRS = [
    ("UPDATE {t}_kids SET note = 'first' WHERE id = {k}01;", "UPDATE {t}_kids SET pid = {k}05 WHERE id = {k}01 RETURNING id, pid, note;"),
    ("UPDATE {t}_kids SET pid = {k}15 WHERE id = {k}11;", "UPDATE {t}_kids SET note = note || ' second' WHERE id = {k}11 RETURNING id, pid, note;"),
    ("UPDATE {t}_kids SET pid = {k}25 WHERE id = {k}21;", "UPDATE {t}_kids SET pid = pid + 1, note = 'second' WHERE id = {k}21 RETURNING id, pid, note;"),
    ("DELETE FROM {t}_kids WHERE id = {k}31;", "UPDATE {t}_kids SET pid = {k}35 WHERE id = {k}31 RETURNING id;"),
    ("UPDATE {t}_kids SET pid = {k}45 WHERE pid = {k}40;", "UPDATE {t}_kids SET pid = {k}46 WHERE pid = {k}40 RETURNING id;"),
    ("UPDATE {t}_kids SET pid = {k}55, note = 'first' WHERE id = {k}51;", "UPDATE {t}_kids SET pid = {k}56 WHERE id = {k}51 AND note = 'pre' RETURNING id;"),
]
WAITING_KEYS = {"main": "7", "f": "8"}
WAITING_READ = "SELECT id, pid, note FROM {t}_kids WHERE id BETWEEN {k}{n}0 AND {k}{n}9 ORDER BY id;"

TICKED = ("CREATE TABLE {t} (id int PRIMARY KEY, a int NOT NULL, note text);\n"
          "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n"
          "CREATE SEQUENCE {t}_ticks;\n"
          "ALTER TABLE {t} ENABLE ROW LEVEL SECURITY;\n"
          "CREATE POLICY {t}_see ON {t} FOR SELECT USING (true);\n"
          "CREATE POLICY {t}_add ON {t} FOR INSERT WITH CHECK (a < 1000);\n"
          "CREATE POLICY {t}_change ON {t} FOR UPDATE USING (a < 100) WITH CHECK (a < 120);\n"
          "GRANT SELECT, INSERT, UPDATE ON {t} TO bob;\n"
          "GRANT USAGE ON SEQUENCE {t}_ticks TO bob;\n")
BOB_UPSERT = sun2.BOB + "INSERT INTO {t} (id, a, note) VALUES "
VOLATILE_SET = [
    (None, BOB_UPSERT + "(1, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 50 + floor(random())::int RETURNING id, a;"),
    (None, BOB_UPSERT + "(2, 1, 'x') ON CONFLICT (id) DO UPDATE SET note = 'late ' || (clock_timestamp() > timestamptz '2020-01-01')::text "
           "RETURNING id, note;"),
    (None, BOB_UPSERT + "(3, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('{t}_ticks')::int RETURNING id, a;"),
    (None, BOB_UPSERT + "(4, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 200 + floor(random())::int;"),
    (None, BOB_UPSERT + "(30, 30, 'new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;"),
    (None, BOB_UPSERT + "(5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = {t}.a + floor(random())::int, note = excluded.note RETURNING id, a, note;"),
    (None, BOB_UPSERT + "(5, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 51 RETURNING id, a;"),
    (None, sun2.BOB + "UPDATE {t} SET a = 52 + floor(random())::int WHERE id = 5 RETURNING id, a;"),
    ("f", BOB_UPSERT + "(6, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 60 + floor(random())::int RETURNING id, a;"),
    ("f", BOB_UPSERT + "(7, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = nextval('{t}_ticks')::int RETURNING id, a;"),
    ("f", BOB_UPSERT + "(8, 1, 'x') ON CONFLICT (id) DO UPDATE SET a = 300 + floor(random())::int;"),
    ("f", BOB_UPSERT + "(31, 31, 'f new') ON CONFLICT (id) DO UPDATE SET a = floor(random())::int RETURNING id, a;"),
    ("f", BOB_UPSERT + "(31, 31, 'again') ON CONFLICT (id) DO UPDATE SET a = 31 + floor(random())::int, note = excluded.note RETURNING id, a, note;"),
]

TYPED = ("CREATE TABLE {t} (id int PRIMARY KEY, n numeric(6,1) UNIQUE, at timestamp(0) UNIQUE, tag varchar(3) UNIQUE, note text);\n"
         "INSERT INTO {t} SELECT k, k, timestamp '2026-01-01 00:00:00' + k * interval '1 hour', 'tg' || k, 'n' || k FROM generate_series(1, 8) k;\n"
         "CREATE TYPE {t}_pair AS (x int, y text);\n"
         "CREATE TABLE {t}_boxes (id int PRIMARY KEY, p {t}_pair, note text);\n"
         "INSERT INTO {t}_boxes VALUES (1, ROW(1, 'a'), 'n1'), (2, ROW(2, 'b'), 'n2'), (5, ROW(5, 'e'), 'n5');\n")
GIVEN_VALUES = [
    (None, "INSERT INTO {t} (id, n, note) VALUES (101, 1.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} (id, n, note) VALUES (102, 2.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'hit ' || excluded.n RETURNING id, n, note;"),
    (None, "INSERT INTO {t} (id, at, note) VALUES (103, '2026-01-01 03:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'at hit' RETURNING id, note;"),
    (None, "INSERT INTO {t} (id, tag, note) VALUES (104, 'tg4  ', 'x') ON CONFLICT (tag) DO UPDATE SET note = 'tag hit' RETURNING id, note;"),
    (None, "INSERT INTO {t} (id, n, note) VALUES (105, 9.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id, n;"),
    (None, "INSERT INTO {t} (id, n, note) VALUES (106, 99999.96, 'x') ON CONFLICT (n) DO NOTHING;"),
    (None, "INSERT INTO {t} (id, tag, note) VALUES (107, 'long', 'x') ON CONFLICT (tag) DO NOTHING;"),
    (None, "INSERT INTO {t} (id, note) VALUES (1.4, 'x') ON CONFLICT (id) DO UPDATE SET note = 'int hit' RETURNING id, note;"),
    (None, "INSERT INTO {t}_boxes VALUES (1, ROW(9, 'z'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;"),
    (None, "INSERT INTO {t}_boxes (id, p.y) VALUES (3, 'c') ON CONFLICT (id) DO NOTHING RETURNING id, p;"),
    (None, "INSERT INTO {t}_boxes (id, p.y, note) VALUES (2, 'q', 'x') ON CONFLICT (id) DO UPDATE SET note = 'box hit' RETURNING id, p, note;"),
    (None, "SELECT id, note FROM {t} WHERE id IN (1, 2, 3, 4, 101, 102, 103, 104) ORDER BY id;"),
    ("f", "INSERT INTO {t} (id, n, note) VALUES (201, 5.04, 'x') ON CONFLICT (n) DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} (id, n, note) VALUES (202, 6.04, 'x') ON CONFLICT (n) DO UPDATE SET note = 'f hit ' || excluded.n RETURNING id, n, note;"),
    ("f", "INSERT INTO {t} (id, at, note) VALUES (203, '2026-01-01 07:00:00.4', 'x') ON CONFLICT (at) DO UPDATE SET note = 'f at hit' RETURNING id, note;"),
    ("f", "INSERT INTO {t}_boxes VALUES (5, ROW(8, 'y'), 'x') ON CONFLICT (id) DO UPDATE SET p = excluded.p RETURNING id, p;"),
    ("f", "SELECT id, note FROM {t} WHERE id IN (5, 6, 7, 201, 202, 203) ORDER BY id;"),
]

TWICE = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, note text);\n"
         "INSERT INTO {t} SELECT k, k * 10, 'n' || k FROM generate_series(1, 8) k;\n")
GIVEN_TWICE = [
    (None, "INSERT INTO {t} VALUES (3, 300, 'a'), (3, 301, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;"),
    (None, "INSERT INTO {t} VALUES (50, 500, 'a'), (50, 501, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;"),
    (None, "INSERT INTO {t} VALUES (51, 510, 'a'), (51, 511, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;"),
    (None, "INSERT INTO {t} VALUES (52, 20, 'a'), (53, 20, 'b') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note;"),
    (None, "INSERT INTO {t} VALUES (1, 540, 'a'), (4, 550, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;"),
    (None, "SELECT id, code, note FROM {t} WHERE id IN (1, 2, 3, 4, 50, 51, 52, 53) ORDER BY id;"),
    ("f", "INSERT INTO {t} VALUES (8, 800, 'a'), (8, 801, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;"),
    ("f", "INSERT INTO {t} VALUES (60, 600, 'a'), (60, 601, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note;"),
    ("f", "INSERT INTO {t} VALUES (61, 610, 'a'), (61, 611, 'b') ON CONFLICT (id) DO NOTHING RETURNING id, note;"),
    ("f", "INSERT INTO {t} VALUES (62, 70, 'a'), (63, 70, 'b') ON CONFLICT (code) DO UPDATE SET note = {t}.note || excluded.note;"),
    ("f", "INSERT INTO {t} VALUES (5, 640, 'a'), (6, 650, 'b') ON CONFLICT (id) DO UPDATE SET note = excluded.note RETURNING id, note;"),
    ("f", "SELECT id, code, note FROM {t} WHERE id IN (5, 6, 7, 8, 60, 61, 62, 63) ORDER BY id;"),
]

TIDIED = ("CREATE TABLE {t} (id int PRIMARY KEY, email text UNIQUE, note text);\n"
          "INSERT INTO {t} SELECT k, 'u' || k || '@x', 'n' || k FROM generate_series(1, 8) k;\n"
          "CREATE SEQUENCE {t}_calls;\n"
          "CREATE FUNCTION {t}_tidy() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM nextval('{t}_calls'); "
          "NEW.email := lower(NEW.email); IF NEW.note = 'skip' THEN RETURN NULL; END IF; RETURN NEW; END $$;\n"
          "CREATE TRIGGER {t}_tidy BEFORE INSERT ON {t} FOR EACH ROW EXECUTE FUNCTION {t}_tidy();\n")
TRIGGER_BEFORE_CONFLICT = [
    (None, "INSERT INTO {t} VALUES (20, 'U1@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (21, 'U2@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'hit ' || excluded.email RETURNING id, email, note;"),
    (None, "INSERT INTO {t} VALUES (22, 'U3@X', 'x') ON CONFLICT DO NOTHING RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (23, 'New@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;"),
    (None, "INSERT INTO {t} VALUES (4, 'u4@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;"),
    (None, "INSERT INTO {t} VALUES (5, 'other@x', 'x') ON CONFLICT (id) DO UPDATE SET note = 'id hit' RETURNING id, note;"),
    (None, "SELECT last_value FROM {t}_calls;"),
    (None, "SELECT id, email, note FROM {t} WHERE id IN (1, 2, 3, 4, 5, 20, 21, 22, 23) ORDER BY id;"),
    ("f", "INSERT INTO {t} VALUES (30, 'U6@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id;"),
    ("f", "INSERT INTO {t} VALUES (31, 'U7@X', 'x') ON CONFLICT (email) DO UPDATE SET note = 'f hit ' || excluded.email RETURNING id, email, note;"),
    ("f", "INSERT INTO {t} VALUES (32, 'Fresh@X', 'x') ON CONFLICT (email) DO NOTHING RETURNING id, email;"),
    ("f", "INSERT INTO {t} VALUES (8, 'u8@x', 'skip') ON CONFLICT (id) DO UPDATE SET note = 'never' RETURNING id;"),
    ("f", "SELECT id, email, note FROM {t} WHERE id IN (6, 7, 8, 30, 31, 32) ORDER BY id;"),
    (None, "SELECT last_value FROM {t}_calls;"),
]

GONE_PAIR = "SELECT (SELECT count(*) FROM {t} WHERE id = 3), (SELECT count(*) FROM {t}_kids WHERE id = 30);"
ALTERED_WHILE_PENDING = [
    (None, "BEGIN; DELETE FROM {t} WHERE id = 1; ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk NOT DEFERRABLE; COMMIT;"),
    (None, w13.ORPHANS),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 8; ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk NOT DEFERRABLE; COMMIT; SELECT 'changed';"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 2; DELETE FROM {t}_kids WHERE id = 20; COMMIT; SELECT 'both gone';"),
    (None, "ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk DEFERRABLE INITIALLY DEFERRED;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 2; DELETE FROM {t}_kids WHERE id = 20; COMMIT; SELECT 'both gone';"),
    (None, "BEGIN; DECLARE c CURSOR FOR SELECT id FROM {t}_kids ORDER BY id; FETCH c; "
           "ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;"),
    (None, "BEGIN; DELETE FROM {t} WHERE id = 3; ALTER TABLE {t}_kids ALTER CONSTRAINT {t}_kids_fk DEFERRABLE INITIALLY IMMEDIATE; COMMIT;"),
    (None, w13.ORPHANS),
    ("f", "BEGIN; DELETE FROM {t} WHERE id = 3; DELETE FROM {t}_kids WHERE id = 30; COMMIT; SELECT 'f both gone';"),
    ("f", GONE_PAIR),
]

LETTERS = "a b c d f g h i j k l m n o p q s t u v w x y z".split()
LETTERED = ("CREATE TABLE {t} (id int PRIMARY KEY, code int UNIQUE, " + ", ".join(f"{letter} int" for letter in LETTERS)
            + ", rec int, key int, cnt int, seq int, branch text, lvl int, UNIQUE (a, b));\n"
            "INSERT INTO {t} SELECT gs, gs * 10, " + ", ".join("gs" for _ in LETTERS) + ", gs, gs, gs, gs, 'b', gs FROM generate_series(1, 8) gs;\n"
            "CREATE TABLE {t}_kids (id int PRIMARY KEY, pid int REFERENCES {t}, pcode int REFERENCES {t} (code), a int, b int, k int, n int, "
            "up int REFERENCES {t}_kids, FOREIGN KEY (a, b) REFERENCES {t} (a, b));\n"
            "INSERT INTO {t}_kids SELECT gs * 10, gs, gs * 10, gs, gs, gs, gs, NULL FROM generate_series(1, 6) gs;\n")
LETTER_NAMES = [
    (None, "ALTER TABLE {t} ADD COLUMN e int;"),
    (None, "INSERT INTO {t} (id, code, a, b, e, k, n) VALUES (10, 100, 10, 10, 1, 1, 1) RETURNING id, e, k, n;"),
    (None, "UPDATE {t} SET code = 110, e = e + 1, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 10 RETURNING code, e, i, s, t, rec, key;"),
    (None, "UPDATE {t} SET code = 20 WHERE id = 10;"),
    (None, "UPDATE {t} SET a = 2, b = 2 WHERE id = 10;"),
    (None, "DELETE FROM {t} WHERE id = 2;"),
    (None, "DELETE FROM {t} WHERE id = 8 RETURNING id, e, cnt, seq, branch, lvl;"),
    (None, "INSERT INTO {t}_kids (id, pid, pcode, a, b) VALUES (70, 99, 10, 1, 1);"),
    (None, "INSERT INTO {t}_kids (id, pid, pcode, a, b, k, n) VALUES (70, 1, 10, 1, 1, 7, 7) RETURNING id, k, n;"),
    (None, "UPDATE {t}_kids SET k = k + 1, up = 10 WHERE id = 20 RETURNING k, up;"),
    (None, "DELETE FROM {t}_kids WHERE id = 10;"),
    ("f", "DELETE FROM {t} WHERE id = 2;"),
    ("f", "DELETE FROM {t} WHERE id = 7 RETURNING id, e, cnt, seq, branch, lvl;"),
    ("f", "INSERT INTO {t} (id, code, a, b, e, k, n) VALUES (11, 200, 11, 11, 2, 2, 2) RETURNING id, e, k, n;"),
    ("f", "UPDATE {t} SET code = 210, e = 3, i = 5, s = 6, t = 7, rec = 8, key = 9 WHERE id = 11 RETURNING code, e, i, s, t, rec, key;"),
    ("f", "UPDATE {t} SET code = 40 WHERE id = 11;"),
    ("f", "INSERT INTO {t}_kids (id, pid, pcode, a, b) VALUES (80, 98, 10, 1, 1);"),
    ("f", "INSERT INTO {t}_kids (id, pid, pcode, a, b, k, n) VALUES (80, 5, 50, 5, 5, 8, 8) RETURNING id, k, n;"),
    ("f", "UPDATE {t}_kids SET k = k + 1, up = 60 WHERE id = 50 RETURNING k, up;"),
    ("f", "DELETE FROM {t}_kids WHERE id = 60;"),
]

CASCADE_ROWS = 2000
CASCADE_LIMIT = 20.0
CASCADE_BRANCH = None


def main() -> int:
    if len(sys.argv) != 2 or sys.argv[1] not in CHECKS:
        print(f"usage: rb_w14.py <{'|'.join(CHECKS)}>", file=sys.stderr)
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


def check_retyped_key_rows(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", RETYPED, ["", "_kids"], RETYPED_KEY_ROWS, 2,
                   "statements, most of them ALTER COLUMN ... TYPE ... USING on a column of a foreign key between two enabled tables")


def check_waiting_reference_set(cluster: "rb.Cluster") -> None:
    cluster.ok(PARENTS.format(t="shop") + PARENTS.format(t="twin"))
    sun2.enable(cluster, ["shop", "shop_kids"], ["f"])
    differences: list[str] = []
    for branch, key in WAITING_KEYS.items():
        for number, (first, second) in enumerate(WAITING_PAIRS):
            read = WAITING_READ.replace("{k}", key).replace("{n}", str(number))
            try:
                nxt.compare_race(cluster, differences, branch, "shop", "twin", first.replace("{k}", key), second.replace("{k}", key), read)
            except rb.JudgeFailure as failure:
                differences.append(f"first `{first.replace('{k}', key).replace('{t}', 'shop')}`, then "
                                   f"`{second.replace('{k}', key).replace('{t}', 'shop')}` on {branch}: {str(failure)[:300]}")
    rb.expect(not differences, f"{len(differences)} differences from plain tables in {len(WAITING_PAIRS) * len(WAITING_KEYS)} pairs of sessions that "
              "write one referencing row, the second while the first is uncommitted (shop and shop_kids are the enabled tables): "
              + "; ".join(differences))


def check_volatile_set(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, sun2.ROLES, TICKED, [""], VOLATILE_SET, 5,
                   "statements by a role under an update policy, most of them INSERT ... ON CONFLICT DO UPDATE with a volatile function in SET")


def check_given_values(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TYPED, ["", "_boxes"], GIVEN_VALUES, 5,
                   "INSERT ... ON CONFLICT statements whose given value the column's type rounds, cuts or builds")


def check_given_twice(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TWICE, [""], GIVEN_TWICE, 6,
                   "INSERT ... ON CONFLICT statements, most of them with two given rows that meet one row")


def check_trigger_before_conflict(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", TIDIED, [""], TRIGGER_BEFORE_CONFLICT, 5,
                   "INSERT ... ON CONFLICT statements on a table whose BEFORE INSERT row trigger changes the given row")


def check_altered_while_pending(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", w13.DEFERRED_PAIR, ["", "_kids"], ALTERED_WHILE_PENDING, 2,
                   "transactions that run ALTER CONSTRAINT on a deferrable foreign key while a check or a cursor is open")


def check_letter_names(cluster: "rb.Cluster") -> None:
    sun2.flat_twin(cluster, "", LETTERED, ["", "_kids"], LETTER_NAMES, 9,
                   "statements on tables whose columns have one-letter names and the names rec, key, cnt, seq, branch and lvl")


def timed(cluster: "rb.Cluster", sql: str, branch: str | None) -> float:
    started = time.monotonic()
    cluster.ok(sql, branch)
    return time.monotonic() - started


def check_cascade_delete_cost(cluster: "rb.Cluster") -> None:
    rows = CASCADE_ROWS
    cluster.ok("ALTER SYSTEM SET autovacuum = off;\nSELECT pg_reload_conf();\n")
    for table in ("orders", "plain_orders"):
        cluster.ok(f"CREATE TABLE {table} (id int PRIMARY KEY, note text);\n"
                   f"INSERT INTO {table} SELECT k, 'o' FROM generate_series(1, {rows * 6}) k;\n"
                   f"CREATE TABLE {table}_lines (id int PRIMARY KEY, order_id int NOT NULL REFERENCES {table} ON DELETE CASCADE, qty int);\n"
                   f"INSERT INTO {table}_lines SELECT k, (k + 1) / 2, k FROM generate_series(1, {rows * 12}) k;\n"
                   f"CREATE INDEX {table}_lines_order ON {table}_lines (order_id);\n")
    sun2.enable(cluster, ["orders", "orders_lines"], ["f"])
    where = CASCADE_BRANCH or "main"
    problems: list[str] = []
    figures: list[str] = []
    first = 1
    for state in ("without statistics", "after ANALYZE"):
        if state == "after ANALYZE":
            cluster.ok("ANALYZE orders;\nANALYZE orders_lines;\nANALYZE plain_orders;\nANALYZE plain_orders_lines;\n")
        for _ in range(2):
            delete = f"DELETE FROM {{table}} WHERE id BETWEEN {first} AND {first + rows - 1};"
            first += rows
            plain = timed(cluster, delete.format(table="plain_orders"), None)
            enabled = timed(cluster, delete.format(table="orders"), CASCADE_BRANCH)
            ratio = enabled / plain
            figures.append(f"{state}: {enabled * 1000:.0f} ms against {plain * 1000:.0f} ms, {ratio:.1f} times")
            if ratio > CASCADE_LIMIT:
                rb.time_problem(problems, f"{state}, `{delete.format(table='orders')}` on {where} ({rows} rows, each referenced by two rows under ON DELETE "
                                f"CASCADE) took {enabled * 1000:.0f} ms, {ratio:.1f} times the {plain * 1000:.0f} ms of the same DELETE of a plain "
                                f"table (limit {CASCADE_LIMIT:.0f} times)")
        for guard in ("SELECT count(*), min(id), sum(qty) FROM {table}_lines;",
                      "SELECT count(*), min(id) FROM {table};",
                      f"INSERT INTO {{table}}_lines VALUES (-1, {first - 1}, 0);",
                      f"DELETE FROM {{table}} WHERE id = {first} RETURNING id;",
                      f"SELECT count(*) FROM {{table}}_lines WHERE order_id = {first};"):
            expected = cluster.run(guard.format(table="plain_orders"))
            actual = cluster.run(guard.format(table="orders"), CASCADE_BRANCH)
            if (expected.error, expected.rows) != (actual.error, actual.rows):
                problems.append(f"{state}, `{guard.format(table='orders')}` on {where}: a plain table gives {expected.error or expected.rows!r}, "
                                f"the enabled table {apps.outcome(actual)}")
        first += 1
    print("cascade_delete_cost: " + "; ".join(figures))
    rb.expect(not problems, f"{len(problems)} problems with DELETE of {rows} referenced rows under ON DELETE CASCADE, on {where}: "
              + "; ".join(problems))


CHECKS = {
    "retyped_key_rows": check_retyped_key_rows,
    "waiting_reference_set": check_waiting_reference_set,
    "volatile_set": check_volatile_set,
    "given_values": check_given_values,
    "given_twice": check_given_twice,
    "trigger_before_conflict": check_trigger_before_conflict,
    "altered_while_pending": check_altered_while_pending,
    "letter_names": check_letter_names,
    "cascade_delete_cost": check_cascade_delete_cost,
}

if __name__ == "__main__":
    sys.exit(main())
